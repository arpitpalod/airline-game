-- Migration 0045: playtest fixes (spec 14.36; the owner's findings 1, 6, 7 and 9 of 30 Nov 2026). No rule changes.
--
-- 1. ops_preview: each operating style's on-time now comes from the schedules it would give (hours against each
--    aircraft's window, as the day engine counts it), not from the airline's on-time plus the style's points; and it
--    names the aircraft a style would push past their window ('over_list': registration, hours, window).
-- 6, 7. public.cut_quote (new, read-only): before a schedule change, what it would cut from flights already sold:
--    flights, booked passengers who lose their seats, those within the region's notice (compensation) and the money.
--    For a rotation change, a refit (time on the ground, then the new cabin) and an aircraft leaving the fleet.
-- 9. hub_study: only for an airport in the world's home region (where a base can open); a foreign airport is refused
--    before any money is taken.

-- public.ops_preview
CREATE OR REPLACE FUNCTION public.ops_preview(p_airline uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ra public.airlines%rowtype; rw public.worlds%rowtype; ao public.airline_ops%rowtype;
  cp public.maint_plans%rowtype; cs public.op_styles%rowtype;
  v_day int; v_n int; v_age numeric; v_gq numeric; v_floor numeric := game.param('turn_floor_min');
  v_plans jsonb; v_styles jsonb; v_hedges jsonb; v_usd jsonb;
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then
    raise exception 'This is not your airline';
  end if;
  select * into rw from public.worlds where id = ra.world_id;
  select * into ao from public.airline_ops where airline_id = p_airline;
  select * into cp from public.maint_plans where key = ao.maint_plan;
  select * into cs from public.op_styles where key = ao.op_style;
  v_day := greatest(rw.game_day, 1);
  select count(*), coalesce(avg(greatest(0, v_day - ac.built_day) / 364.0), 0) into v_n, v_age
    from public.aircraft ac join public.aircraft_terms tm on tm.aircraft_id = ac.id
   where ac.airline_id = p_airline and ac.status in ('active', 'grounded', 'refit') and tm.holding <> 'wet';
  -- technical groundings a quarter at today's ages, before the strategy
  v_gq := v_n * game.wparam(ra.world_id, 'ground_prob_day') * (1 + game.wparam(ra.world_id, 'ground_age_k') * v_age) * 91;

  select jsonb_agg(jsonb_build_object(
           'key', mp.key, 'cost_week', round(coalesce(x.v, 0) * mp.rate_mult * cs.hour_cost_mult + mp.fixed_inr_week),
           'fixed_week', mp.fixed_inr_week, 'groundings_qtr', round(v_gq * mp.ground_mult, 1),
           'days_qtr', round(v_gq * mp.ground_mult * (game.wparam(ra.world_id, 'ground_days_min') + game.wparam(ra.world_id, 'ground_days_max')) / 2 * mp.ground_len_mult, 1),
           'otp_delta', mp.otp_delta, 'lock_weeks', mp.lock_weeks, 'setup_inr', mp.setup_inr, 'setup_weeks', mp.setup_weeks)
         order by mp.sort) into v_plans
    from public.maint_plans mp
    left join lateral (select sum(r.trips * 2 * (r.fh * r.maint_usd_fh + r.maint_usd_cycle) * (1 + mp.age_k * r.age_y)) * rw.fx_inr_usd as v
                         from game.ops_rows(p_airline, v_day, rw.crew_rule) r where not r.wet) x on true;

  select jsonb_agg(jsonb_build_object(
           'key', s.key, 'fuel_kg_week', round(coalesce(f.kg, 0) * s.fuel_mult),
           'fuel_week', round(coalesce(f.kg, 0) * s.fuel_mult * rw.fuel_inr_kg),
           'other_week', round(coalesce(f.hours_cost, 0) * (s.hour_cost_mult - 1) + s.allowance_inr_turn * coalesce(f.deps, 0)),
           'trips_week', coalesce(f.trips, 0), 'trips_fit', coalesce(c.fit, 0), 'over', coalesce(c.over, 0),
           -- 0045: on-time from the schedules this style gives (as the day engine counts it), and the aircraft it pushes over
           'otp', round(least(0.99, greatest(0, coalesce(c.otp_sched + cp.otp_delta + s.otp_delta,
                                                          ra.otp - cs.otp_delta + s.otp_delta))), 3),
           'over_list', coalesce(c.over_list, '[]'::jsonb),
           'brand_delta', s.brand_delta)
         order by s.sort) into v_styles
    from public.op_styles s
    left join lateral (
      select sum(r.trips * 2 * r.fuel_kg) as kg, sum(r.trips) as trips,
             sum(r.trips * 2) filter (where not r.wet) as deps,
             sum(r.trips * 2 * r.block_h * r.crew_inr_bh) filter (where not r.wet)
               + sum(r.trips * 2 * (r.fh * r.maint_usd_fh + r.maint_usd_cycle) * cp.rate_mult * (1 + cp.age_k * r.age_y) * rw.fx_inr_usd)
                   filter (where not r.wet) as hours_cost
        from game.ops_rows(p_airline, v_day, rw.crew_rule) r) f on true
    left join lateral (
      select sum(floor(7 * a.window_h / (a.h / a.trips)))::int as fit, count(*) filter (where a.h > 7 * a.window_h)::int as over,
             sum(2 * a.trips * (game.param('otp_base') - game.param('otp_util_k') * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15))
               / nullif(sum(2 * a.trips), 0) as otp_sched,
             jsonb_agg(jsonb_build_object('aircraft_id', a.aircraft_id, 'reg', ac.reg, 'hours', round(a.h, 1), 'window', round(7 * a.window_h),
                                          'otp', round(least(0.99, greatest(0, game.param('otp_base') - game.param('otp_util_k')
                                                   * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15 + cp.otp_delta + s.otp_delta)), 3))
                       order by a.h / a.window_h desc) filter (where a.h > 7 * a.window_h) as over_list
        from (select r.aircraft_id, max(r.window_h) as window_h, sum(r.trips) as trips,
                     sum(r.trips * 2 * (r.block_h + greatest(v_floor, r.turn_min + s.turn_delta_min) / 60)) as h
                from game.ops_rows(p_airline, v_day, rw.crew_rule) r group by r.aircraft_id) a
        join public.aircraft ac on ac.id = a.aircraft_id
       where a.trips > 0) c on true;

  select coalesce(jsonb_agg(jsonb_build_object('week', fh.week, 'share', fh.share, 'price', fh.price_inr_kg) order by fh.week), '[]'::jsonb)
    into v_hedges from public.fuel_hedges fh where fh.airline_id = p_airline;
  -- 0026: dollar hedging: this week's dollar costs, what is bought, and the rate
  select jsonb_build_object(
           'share', ao.usd_hedge_share, 'rate', rw.fx_inr_usd, 'ref', game.wparam(rw.id, 'fx_ref_inr_usd'),
           'premium', game.param('usd_hedge_premium'), 'step', game.param('usd_hedge_step'), 'max', game.param('usd_hedge_max'),
           'expected', game.fx_expect(rw.id, game.param('hedge_lead_weeks')::int * 7),
           'lock', round(case when game.param('hedge_expected') >= 1 then game.fx_expect(rw.id, game.param('hedge_lead_weeks')::int * 7) else rw.fx_inr_usd end
                         * (1 + game.param('usd_hedge_premium')), 3),
           'week_usd', coalesce((select sum(d.usd_cost_usd) from public.airline_daily d
                                  where d.airline_id = p_airline and d.game_day > rw.game_day - 7), 0),
           'bought', coalesce((select jsonb_agg(jsonb_build_object('week', uh.week, 'share', uh.share, 'rate', uh.rate_inr_usd) order by uh.week)
                                 from public.usd_hedges uh where uh.airline_id = p_airline), '[]'::jsonb))
    into v_usd;

  return jsonb_build_object(
    'day', v_day, 'aircraft', v_n, 'avg_age', round(v_age, 1),
    'plan', ao.maint_plan, 'plan_next', ao.maint_next, 'plan_next_day', ao.maint_next_day, 'locked_until', ao.maint_locked_until,
    'style', ao.op_style, 'hedge_share', ao.hedge_share,
    'fuel_price', rw.fuel_inr_kg, 'fuel_normal', rw.fuel_walk, 'hedge_premium', game.param('hedge_premium'),
    'fuel_expected', game.fuel_expect(rw.id, game.param('hedge_lead_weeks')::int * 7),
    'fuel_lock', round(case when game.param('hedge_expected') >= 1 then game.fuel_expect(rw.id, game.param('hedge_lead_weeks')::int * 7) else rw.fuel_inr_kg end
                       * (1 + game.param('hedge_premium')), 2),
    'hedge_lead_weeks', game.param('hedge_lead_weeks'), 'hedges', v_hedges, 'usd', v_usd,
    'plans', v_plans, 'styles', v_styles);
end $function$;

-- public.hub_study
CREATE OR REPLACE FUNCTION public.hub_study(p_airline uuid, p_hub text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  v_hub text := upper(p_hub);
  v_day int; v_cost numeric; v_w numeric; v_grow numeric; v_grow_i numeric; v_fi numeric; v_region text;
  v_sb numeric; v_sl numeric; v_su numeric; v_lam float8 := game.param('nest_lambda');
  v_res jsonb; v_sug text[]; v_w0 int;
begin
  rw := game.actor(p_airline); v_day := rw.game_day + 1; v_region := game.world_region(rw.id); v_w0 := game.week_of(v_day);
  if not exists (select 1 from public.airports where iata = v_hub and v_region = any (seen_in)) then
    raise exception 'There is no airport % in this world', p_hub;
  end if;
  -- 0045: a hub is where you can open a base, so only in the world's home region (finding 9)
  if (select home from public.airports where iata = v_hub) is distinct from v_region then
    raise exception 'A hub study is for airports where you can open a base; % is not one. A route study shows a market abroad.', v_hub;
  end if;
  v_cost := game.param('hub_study_inr');
  v_w := game.param('hub_study_width');
  perform game.book(p_airline, v_day, -v_cost, 'study', format('Hub and route study, %s', v_hub), -v_cost);

  v_grow := power(1 + game.wparam(rw.id, 'growth_year'), (v_day - 1) / 364.0) * rw.demand_scale;
  v_grow_i := power(1 + game.wparam(rw.id, 'growth_year_intl'), (v_day - 1) / 364.0) * rw.demand_scale;
  v_fi := coalesce(rw.fare_index, 1);
  select f.biz, f.lei, f.bud into v_sb, v_sl, v_su from public.season_factors f
   where f.month = ((game.param('season_start_month')::int - 1 + (((v_day - 1) % 364) * 12) / 364) % 12) + 1;

  -- every route out of the hub with a market of its own, to an airport this world shows
  drop table if exists pg_temp._hs;
  create temp table _hs on commit drop as
  select case when m.a = v_hub then m.b else m.a end as x, m.km::float8 as km, m.ref_fare::float8 as ref, m.intl,
         m.n_biz::float8 * v_sb * coalesce(gg.gb, 1) as nb, m.n_lei::float8 * v_sl * coalesce(gg.gl, 1) as nl,
         m.n_bud::float8 * v_su * coalesce(gg.gu, 1) as nu,   -- 0041: with the next 26 weeks' gems
         case when m.intl then v_grow_i else v_grow end as gr,
         0::float8 as loc, 0::float8 as con
    from public.markets m
    join public.airports ap on ap.iata = case when m.a = v_hub then m.b else m.a end
    left join lateral (select 1 + sum(gx.fb - 1) / 26 as gb, 1 + sum(gx.fl - 1) / 26 as gl, 1 + sum(gx.fu - 1) / 26 as gu
                         from game.gem_market(rw.id, m.a, m.b, v_w0, v_w0 + 25) gx) gg on true
   where v_hub in (m.a, m.b) and v_region = any (ap.seen_in);
  -- its own travellers a week each way: one airline, two round trips a day, reference fare (as the route study)
  update pg_temp._hs set loc = 7 * gr * (
      nb * exp(u.b) / (1 + exp(u.b)) + nl * exp(u.l) / (1 + exp(u.l)) + nu * exp(u.u) / (1 + exp(u.u)))
    from (select x as xx,
                 game.param('seg_biz_a') - game.wparam(rw.id, 'seg_biz_price') * v_fi + game.param('seg_biz_freq') * ln(3)
                   + game.param('seg_biz_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as b,
                 game.param('seg_lei_a') - game.wparam(rw.id, 'seg_lei_price') * v_fi + game.param('seg_lei_freq') * ln(3)
                   + game.param('seg_lei_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as l,
                 game.param('seg_bud_a') - game.wparam(rw.id, 'seg_bud_price') * v_fi + game.param('seg_bud_freq') * ln(3)
                   + game.param('seg_bud_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as u
            from pg_temp._hs) u
   where u.xx = x;

  -- the markets between two of them that a connection through the hub could serve: daily connections at
  -- hub_study_conn_pct of the two reference fares, against the world's nonstops on the market and the airlines outside it
  drop table if exists pg_temp._hp;
  create temp table _hp on commit drop as
  with nst as (
    select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, sum(ro.weekly_trips)::float8 / 7 as f,
           count(distinct r.airline_id) as n
      from public.routes r join public.rotations ro on ro.route_id = r.id
     where r.world_id = rw.id and r.status = 'open'
     group by 1, 2)
  select s1.x as a, s2.x as b, mk.km::float8 as km, (s1.km + s2.km) / mk.km as det,
         game.param('hub_study_conn_pct') * (s1.ref + s2.ref) / mk.ref_fare as pf,
         coalesce(nst.f, 0) as nf, coalesce(nst.n, 0) as nn,
         pa.home is distinct from v_region and pb.home is distinct from v_region and game.param('outside_on') > 0 as outside,
         mk.n_biz::float8 * v_sb * coalesce(gg.gb, 1) as nb, mk.n_lei::float8 * v_sl * coalesce(gg.gl, 1) as nl,
         mk.n_bud::float8 * v_su * coalesce(gg.gu, 1) as nu,
         case when mk.intl then v_grow_i else v_grow end as gr, 0::float8 as wk
    from pg_temp._hs s1
    join pg_temp._hs s2 on s1.x < s2.x
    join public.markets mk on mk.a = s1.x and mk.b = s2.x
    join public.airports pa on pa.iata = mk.a
    join public.airports pb on pb.iata = mk.b
    left join nst on nst.a = mk.a and nst.b = mk.b
    left join lateral (select 1 + sum(gx.fb - 1) / 26 as gb, 1 + sum(gx.fl - 1) / 26 as gl, 1 + sum(gx.fu - 1) / 26 as gu
                         from game.gem_market(rw.id, mk.a, mk.b, v_w0, v_w0 + 25) gx) gg on true
   where s1.km + s2.km <= game.param('conn_calc_detour') * mk.km
     and s1.km >= game.param('conn_min_leg_km') and s2.km >= game.param('conn_min_leg_km');
  -- travellers a week each way, the three types summed
  update pg_temp._hp p set wk = 7 * p.gr * t.v
    from (select q.a as qa, q.b as qb, sum(case s.seg when 'biz' then q.nb when 'lei' then q.nl else q.nu end
                   * game.sell_x(c.u, v_lam) * game.sell_k(game.sell_x(c.u, v_lam)
                     + case when q.nf > 0 then game.sell_x(n.u, v_lam) else 0 end
                     + case when q.outside then game.sell_x(o.u, v_lam) else 0 end, v_lam)) as v
            from pg_temp._hp q
           cross join (values ('biz'), ('lei'), ('bud')) s(seg)
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price')
                                        * (q.pf + game.param('conn_stop_' || s.seg) + game.param('conn_detour_' || s.seg) * (q.det - 1))
                                      + game.param('seg_' || s.seg || '_freq') * ln(2) as u) c
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price') * v_fi
                                      + game.param('seg_' || s.seg || '_freq') * ln(1 + q.nf) as u) n
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price')
                                        * (v_fi * game.param('outside_fare') + case when q.km > game.param('outside_nonstop_km') then game.param('conn_stop_' || s.seg) else 0 end)
                                      + game.param('seg_' || s.seg || '_freq') * ln(1 + game.param('outside_freq'))
                                      + game.param('seg_' || s.seg || '_brand') * (game.param('outside_brand') - 50) / 50 as u) o
           group by q.a, q.b) t
   where t.qa = p.a and t.qb = p.b;
  update pg_temp._hs s set con = coalesce((select sum(p.wk) from pg_temp._hp p where s.x in (p.a, p.b)), 0);

  -- the suggested network: the best hub_study_spokes routes by own and connecting travellers
  select array_agg(x order by loc + con desc) into v_sug
    from (select x, loc, con from pg_temp._hs order by loc + con desc limit game.param('hub_study_spokes')::int) q;

  -- each figure gets its own error
  with mine as (
    select case when r.origin = v_hub then r.dest else r.origin end as x, pl.network
      from public.routes r join public.route_plans pl on pl.route_id = r.id
     where r.airline_id = p_airline and r.status = 'open' and v_hub in (r.origin, r.dest)),
  fly as (
    select case when r.origin = v_hub then r.dest else r.origin end as x, count(distinct r.airline_id) as n
      from public.routes r where r.world_id = rw.id and r.status = 'open' and v_hub in (r.origin, r.dest)
       and exists (select 1 from public.rotations ro where ro.route_id = r.id)
     group by 1),
  e as (select x, greatest(0.3, 1 + v_w / 2 * game.rand_normal()) as e1, greatest(0.3, 1 + v_w / 2 * game.rand_normal()) as e2 from pg_temp._hs)
  select jsonb_build_object(
    'hub', v_hub, 'game_day', v_day, 'cost_inr', v_cost, 'width', v_w,
    'spokes', (select coalesce(jsonb_agg(jsonb_build_object(
                  'x', s.x, 'km', round(s.km), 'intl', s.intl, 'own_wk', round(s.loc * e.e1), 'conn_wk', round(s.con * e.e2),
                  'carriers', coalesce(f.n, 0), 'yours', mi.x is not null, 'network', coalesce(mi.network, false),
                  'suggested', s.x = any (v_sug)) order by s.loc + s.con desc), '[]'::jsonb)
                 from (select * from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int) s
                 join e on e.x = s.x
                 left join fly f on f.x = s.x
                 left join mine mi on mi.x = s.x),
    'markets', (select coalesce(jsonb_agg(jsonb_build_object(
                  'a', p.a, 'b', p.b, 'conn_wk', round(p.wk * greatest(0.3, 1 + v_w / 2 * game.rand_normal())),
                  'detour', round(p.det::numeric, 2), 'nonstops', p.nn, 'outside', p.outside) order by p.wk desc), '[]'::jsonb)
                 from (select * from pg_temp._hp order by wk desc limit game.param('hub_study_markets')::int) p),
    'now', (select jsonb_build_object('spokes', count(*),
                     'conn_wk', round(coalesce((select sum(p.wk) from pg_temp._hp p
                                                 where p.a in (select x from mine) and p.b in (select x from mine)), 0)
                                      * greatest(0.3, 1 + v_w / 2 * game.rand_normal())))
              from mine),
    'suggested', jsonb_build_object('spokes', to_jsonb(v_sug),
                   'conn_wk', round(coalesce((select sum(p.wk) from pg_temp._hp p where p.a = any (v_sug) and p.b = any (v_sug)), 0)
                                    * greatest(0.3, 1 + v_w / 2 * game.rand_normal()))),
    -- 0041: the gems at the hub and on its routes in the next 26 weeks
    'gems', (select coalesce(jsonb_agg(jsonb_build_object('kind', q.name, 'at', q.at, 'from_week', q.w1, 'to_week', q.w2) order by q.w1), '[]'::jsonb)
               from (select k.name, coalesce(case when gr.scope = 'pair' then gr.a || '-' || gr.b end, gr.a) as at, min(gr.week) as w1, max(gr.week) as w2
                       from game.gem_rows(rw.id, v_w0, v_w0 + 25) gr join public.gem_kinds k on k.key = gr.kind
                      where abs(gr.m - 1) > 0.05
                        and ((gr.scope = 'airport' and (gr.a = v_hub or gr.a in (select x from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int)))
                          or (gr.scope = 'pair' and v_hub in (gr.a, gr.b)))
                      group by k.name, gr.scope, gr.a, gr.b) q),
    'rivals', jsonb_build_object(
      'flying', (select count(distinct r.airline_id) from public.routes r
                  where r.world_id = rw.id and r.status = 'open' and r.airline_id <> p_airline and v_hub in (r.origin, r.dest)),
      'connecting', (select count(distinct r.airline_id) from public.routes r join public.route_plans pl on pl.route_id = r.id
                      where r.world_id = rw.id and r.status = 'open' and r.airline_id <> p_airline and v_hub in (r.origin, r.dest)
                        and pl.network)))
    into v_res;

  update game.world_gems g set known_by = array_append(g.known_by, p_airline)
   where g.world_id = rw.id and not p_airline = any (g.known_by)
     and g.id in (select gr.id from game.gem_rows(rw.id, v_w0, v_w0 + 25) gr
                   where abs(gr.m - 1) > 0.05
                     and ((gr.scope = 'airport' and (gr.a = v_hub or gr.a in (select x from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int)))
                       or (gr.scope = 'pair' and v_hub in (gr.a, gr.b))));
  insert into public.hub_studies (airline_id, world_id, hub, game_day, cost_inr, result)
  values (p_airline, rw.id, v_hub, v_day, v_cost, v_res);
  return v_res;
end $function$;

create or replace function public.cut_quote(p_airline uuid, p_aircraft uuid, p_kind text, p_route uuid default null,
                                            p_trips integer default null, p_seats_econ integer default null,
                                            p_seats_biz integer default null)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
-- 0045 (findings 6 and 7): what a schedule change would cut from flights already sold, before you make it.
-- p_kind 'rotation': this aircraft flies p_trips round trips a week on p_route; 'refit': it spends refit_days on the
-- ground, then flies with p_seats_econ and p_seats_biz; 'remove': it leaves the fleet (returned or sold).
-- For each flight week on sale from the next week of selling, as the weekly selling counts it (game.sell_seats and
-- game.sell_fly): the seats this aircraft takes away, the passengers booked beyond the seats left (both directions,
-- all refunded), and of those the ones on seats cut within the region's notice, who also get compensation
-- (game.cancel_comp). The change takes effect at the next week of selling, which is when the notice is counted from.
-- An estimate: bookings still move until the flights go. Read-only (PostgREST runs it in a read-only transaction).
declare
  ra public.airlines%rowtype; rw public.worlds%rowtype; rc public.aircraft%rowtype;
  v_d0 int; v_day int; v_w int; v_h int; v_back int; v_notice numeric; v_res jsonb;
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then
    raise exception 'This is not your airline';
  end if;
  if p_kind not in ('rotation', 'refit', 'remove') then raise exception 'Unknown change %', p_kind; end if;
  select * into rw from public.worlds where id = ra.world_id;
  select * into rc from public.aircraft where id = p_aircraft and airline_id = p_airline;
  if not found then   -- given back since (the app asks again after acting): nothing left to cut
    return jsonb_build_object('weeks', 0, 'first_week', null, 'last_week', null, 'flights', 0, 'flights_notice', 0, 'pax', 0,
                              'pax_notice', 0, 'refund_inr', 0, 'comp_inr', 0, 'notice_days', game.wparam(rw.id, 'cancel_notice_days'),
                              'routes', '[]'::jsonb, 'gone', true);
  end if;
  v_d0 := rw.game_day + 1;   -- the next day played; the selling that takes the change runs at the next week start
  v_day := case when (v_d0 - 1) % 7 = 0 then v_d0 else ((v_d0 - 1) / 7 + 1) * 7 + 1 end;
  v_w := game.week_of(v_day); v_h := game.param('sale_weeks')::int;
  v_back := v_d0 + game.param('refit_days')::int;   -- as refit_aircraft sets available_day
  v_notice := game.wparam(rw.id, 'cancel_notice_days');

  with mine as (
    select ro.route_id, ro.weekly_trips::numeric as now_t,
           (case when p_kind = 'remove' then 0
                 when p_kind = 'rotation' and ro.route_id = p_route then greatest(0, coalesce(p_trips, 0))
                 else ro.weekly_trips end)::numeric as new_t
      from public.rotations ro where ro.aircraft_id = rc.id
  ), wk as (
    select x.route_id, x.week, x.seats_e::numeric as seats_e, x.seats_b::numeric as seats_b,
           (x.bk_be + x.bk_l + x.bk_u)::numeric as bk_e, x.bk_b::numeric as bk_b,
           x.rev_e / nullif(x.bk_be + x.bk_l + x.bk_u, 0) as fare_e, x.rev_b / nullif(x.bk_b, 0) as fare_b,
           m.km, r.origin, r.dest, mi.now_t, mi.new_t, (x.week - 1) * 7 + 1 as wstart
      from public.route_weeks x
      join mine mi on mi.route_id = x.route_id
      join public.routes r on r.id = x.route_id
      join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
     where x.week >= v_w and x.week < v_w + v_h and x.flown_e is null
       and coalesce(rc.available_day, 0) <= (x.week - 1) * 7 + 1     -- weeks this aircraft is in now
  ), cut as (
    select w.*,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t
                when p_kind = 'refit' then 0 else greatest(0, w.now_t - w.new_t) end as less_t,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t * rc.seats_econ
                when p_kind = 'refit' then w.now_t * greatest(0, rc.seats_econ - coalesce(p_seats_econ, rc.seats_econ))
                else greatest(0, w.now_t - w.new_t) * rc.seats_econ end as less_e,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t * rc.seats_biz
                when p_kind = 'refit' then w.now_t * greatest(0, rc.seats_biz - coalesce(p_seats_biz, rc.seats_biz))
                else greatest(0, w.now_t - w.new_t) * rc.seats_biz end as less_b,
           least(7, greatest(0, v_notice - (w.wstart - v_day))) / 7.0 as sh
      from wk w
  ), lost as (
    select c.*, greatest(0, c.bk_e - greatest(0, c.seats_e - c.less_e)) as lost_e,
                greatest(0, c.bk_b - greatest(0, c.seats_b - c.less_b)) as lost_b
      from cut c where c.less_t > 0 or c.less_e + c.less_b > 0
  ), cn as (   -- as game.sell_fly: of those who cannot board, the ones on seats cut within the notice are compensated
    select l.*, least(l.lost_e, l.less_e * l.sh) as cn_e, least(l.lost_b, l.less_b * l.sh) as cn_b from lost l
  ), money as (
    select c.*, 2 * (c.lost_e * coalesce(c.fare_e, 0) + c.lost_b * coalesce(c.fare_b, 0)) as refund,
           2 * (c.cn_e * game.cancel_comp(rw.id, c.km, c.fare_e) + c.cn_b * game.cancel_comp(rw.id, c.km, c.fare_b)) as comp
      from cn c
  )
  select jsonb_build_object(
           'weeks', count(*), 'first_week', min(week), 'last_week', max(week),
           'flights', round(coalesce(sum(2 * less_t), 0), 1),
           'flights_notice', round(coalesce(sum(2 * less_t * sh), 0), 1),
           'pax', round(coalesce(sum(2 * (lost_e + lost_b)), 0)),
           'pax_notice', round(coalesce(sum(2 * (cn_e + cn_b)), 0)),
           'refund_inr', round(coalesce(sum(refund), 0)),
           'comp_inr', round(coalesce(sum(comp), 0)),
           'notice_days', v_notice,
           'routes', (select coalesce(jsonb_agg(jsonb_build_object('route_id', q.route_id, 'origin', q.origin, 'dest', q.dest,
                                                                   'weeks', q.n, 'flights', q.fl, 'pax', q.px, 'comp_inr', q.cc)
                                                order by q.px desc, q.fl desc), '[]'::jsonb)
                        from (select route_id, min(origin) as origin, min(dest) as dest, count(*) as n,
                                     round(sum(2 * less_t), 1) as fl, round(sum(2 * (lost_e + lost_b))) as px, round(sum(comp)) as cc
                                from money group by route_id) q))
    into v_res from money;
  return v_res;
end $$;
grant execute on function public.cut_quote(uuid, uuid, text, uuid, integer, integer, integer) to authenticated, service_role;
