-- Migration 0058 (spec 14.46; owner, 5 Dec 2026): a new airline starts on a price list, and its first quick wins are
-- three choices across its network, in order of size:
--   1. let autopilot move fares (until then every route sells at the market's reference fare, at the world's fare
--      level, for the whole sale: fares are never set by hand);
--   2. close Saver before departure (until then Saver is sold to the last day);
--   3. overbook (until then one booking a seat).
-- Also, with no change to any result: game.rm_price sets the new fares and adds 0057's estimates of money lost in
-- one statement where it had two, and game.rm_attract takes its snapshot of the offers only when some airline sees
-- its rivals late (0057, switched off, had made a live selling day about a fifth slower).
-- WHAT CHANGES. An airline founded after this starts with all three off. Airlines already flying keep selling as
-- they do (autopilot, their overbooking and Saver closing); so do the computer-run airlines. An airline in a world
-- that has not started yet (World 1: the owner's) starts as a new one does.
-- public.quick_wins gives the airline what each choice is worth from its own last flown weeks.

alter table public.airline_rm add column pricing text not null default 'autopilot' check (pricing in ('list', 'autopilot'));
alter table public.airline_rm drop constraint airline_rm_saver_days_check;
alter table public.airline_rm add constraint airline_rm_saver_days_check check (saver_days in (0, 3, 7, 14, 21));   -- 0: Saver sold to the last day
comment on column public.airline_rm.pricing is 'list: every route at the reference fare for the whole sale; autopilot: fares moved by how each flight sells';

-- every player's airline has its row from here on. Airlines already flying: as they sell today
insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
select a.id, 'balanced', 'standard', 7, 'autopilot' from public.airlines a where not a.is_ai
on conflict (airline_id) do nothing;
-- airlines in worlds not started yet begin as new ones
update public.airline_rm n set pricing = 'list', overbook = 'off', saver_days = 0
  from public.airlines a join public.worlds w on w.id = a.world_id
 where a.id = n.airline_id and w.status = 'setup' and not a.is_ai;
alter table public.airline_rm alter column pricing set default 'list', alter column overbook set default 'off',
                              alter column saver_days set default 0;

create or replace function game.airline_rm_new() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  insert into public.airline_rm (airline_id) values (new.id) on conflict (airline_id) do nothing;
  return new;
end $$;
revoke all on function game.airline_rm_new() from public, anon, authenticated;
create trigger airlines_rm_new after insert on public.airlines
  for each row when (not new.is_ai) execute function game.airline_rm_new();

-- the first choice: the price list or autopilot, for the whole network
create or replace function public.set_pricing(p_airline uuid, p_pricing text) returns void
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_pricing is null or p_pricing not in ('list', 'autopilot') then raise exception 'Choose the price list or autopilot'; end if;
  insert into public.airline_rm (airline_id, pricing) values (p_airline, p_pricing)
  on conflict (airline_id) do update set pricing = excluded.pricing;
end $$;
revoke all on function public.set_pricing(uuid, text) from public, anon;
grant execute on function public.set_pricing(uuid, text) to authenticated, service_role;

-- what each quick win is worth, from the airline's own last four flown flight weeks (each way for the week, as
-- route_weeks): the money they took against the most they could have; business travellers who bought Saver in the
-- last two weeks of selling and what that was below Flexi; seats that flew empty to no-shows on flights sold out
create or replace function public.quick_wins(p_airline uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare n public.airline_rm%rowtype; v_out jsonb;
begin
  if not exists (select 1 from public.airlines a where a.id = p_airline and (a.user_id = auth.uid() or game.is_server())) then
    raise exception 'Not your airline'; end if;
  select * into n from public.airline_rm where airline_id = p_airline;
  with wk as (
    select x.route_id, x.week, x.seats_e, x.noshow, x.denied, x.flown_e,
           dense_rank() over (order by x.week desc) as k
      from public.route_weeks x where x.airline_id = p_airline and x.flown_e is not null and x.seats_e > 0),
  last4 as (select * from wk where k <= 4)
  select jsonb_build_object(
      'pricing', coalesce(n.pricing, 'autopilot'), 'overbook', coalesce(n.overbook, 'standard'), 'saver_days', coalesce(n.saver_days, 7),
      'routes', (select count(*) from public.routes r where r.airline_id = p_airline and r.status = 'open'),
      'weeks', (select count(distinct week) from last4),
      'took', (select round(coalesce(sum(s.earned::float8), 0)::numeric) from last4 l join public.route_week_scores s on s.route_id = l.route_id and s.week = l.week),
      'could', (select round(coalesce(sum(s.could::float8), 0)::numeric) from last4 l join public.route_week_scores s on s.route_id = l.route_id and s.week = l.week),
      'business_on_saver', (select round(coalesce(sum(h.b_bs::float8), 0)::numeric) from last4 l join public.route_week_history h
                              on h.route_id = l.route_id and h.week = l.week and h.sell_week >= l.week - 1),
      'below_flexi', (select round(coalesce(sum(h.b_bs::float8 * (h.price_f - h.price_s)), 0)::numeric) from last4 l join public.route_week_history h
                        on h.route_id = l.route_id and h.week = l.week and h.sell_week >= l.week - 1 and h.price_f > h.price_s),
      'no_show_seats', (select round(coalesce(sum(least(l.noshow, greatest(0, l.seats_e - l.flown_e))::float8), 0)::numeric) from last4 l
                         where l.flown_e + l.noshow >= 0.98 * l.seats_e),
      'denied', (select round(coalesce(sum(l.denied::float8), 0)::numeric) from last4 l))
    into v_out;
  return v_out;
end $$;
revoke all on function public.quick_wins(uuid) from public, anon;
grant execute on function public.quick_wins(uuid) to authenticated, service_role;

-- game.rm_setup
CREATE OR REPLACE FUNCTION game.rm_setup(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
  v_near int := game.param('rm_near_weeks')::int;
  v_es float8 := greatest(1, game.param('rm_early_scale'))::float8;
  v_ed float8 := game.param('rm_early_dom')::float8;
  v_ei float8 := game.param('rm_early_intl')::float8;
  v_ee float8 := game.param('rm_early_event')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_region text := game.world_region(p_world);
  v_z float8; v_zb float8;   -- 0057
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own
  -- price sensitivity in this world against the region's (hidden; the truth)
  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);
  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level
  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx from (select distinct a, b from pg_temp._cap) q;

  -- booking curves over the whole sale, n weeks before the flight week: business, leisure, visiting friends, and the
  -- early tail; p* = the share already decided before week n; band = week n's time band for the bid price
  drop table if exists pg_temp._c2;
  create temp table _c2 on commit drop as
  with k as (select n, (n + 0.5)::float8 as x from generate_series(0, v_h - 1) n),
  raw as (select n, x ^ g.book_shape_biz * exp(greatest(-300, least(300, -x / g.book_scale_biz))) as b, x ^ g.book_shape_lei * exp(greatest(-300, least(300, -x / g.book_scale_lei))) as l,
                 x ^ g.book_shape_bud * exp(greatest(-300, least(300, -x / g.book_scale_bud))) as u, x * exp(greatest(-300, least(300, -x / v_es))) as e from k),
  nrm as (select n, b / sum(b) over () as b, l / sum(l) over () as l, u / sum(u) over () as u, e / sum(e) over () as e from raw)
  select n, b, l, u, e,
         coalesce(sum(b) over w, 0) as pb, coalesce(sum(l) over w, 0) as pl, coalesce(sum(u) over w, 0) as pu,
         coalesce(sum(e) over w, 0) as pe,
         case when n <= 1 then 0 when n <= 4 then 1 when n <= 12 then 2 else 3 end as band
    from nrm window w as (order by n desc rows between unbounded preceding and 1 preceding);

  -- festivals and events by market and flight week (as the first engine), for demand, the early tail and the
  -- computer-run airlines' Top fares weeks
  drop table if exists pg_temp._ev2;
  create temp table _ev2 on commit drop as
  select q.a, q.b, q.week,
         (1 + sum(e.biz - 1) / 7.0)::float8 as fb, (1 + sum(e.lei - 1) / 7.0)::float8 as fl, (1 + sum(e.bud - 1) / 7.0)::float8 as fu
    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b) q
    join public.airports pa on pa.iata = q.a
    join public.airports pb on pb.iata = q.b
    cross join generate_series(0, 6) dd
    join public.demand_events e
      on (((q.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not q.intl)
     and (e.airports is null or q.a = any (e.airports) or q.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))
   group by q.a, q.b, q.week;

  -- each flight week on sale: its seats, what is sold, its levers (week, then route, then network), and the parts of
  -- travellers' choice that do not depend on its fares
  drop table if exists pg_temp._r2;
  create temp table _r2 on commit drop as
  with ax as materialized (
    select q.airline_id, t.d_biz, t.d_lei, t.d_bud
      from (select distinct airline_id from pg_temp._cap) q cross join lateral game.anc_terms(q.airline_id) t)
  select x.route_id, x.week, x.week - v_w as n, x.airline_id, c.a, c.b, m.intl, m.km::float8 as km,
         m.ref_fare::float8 as ref, m.ref_fare::float8 * coalesce(rw.fare_index, 1)::float8 as rp,
         case when m.intl then 1 + coalesce(po.usd_share, 0) * (rw.fx_inr_usd / game.wparam(p_world, 'fx_ref_inr_usd') - 1) else 1 end::float8 as fxm,
         c.seats_e as se, c.seats_b as sb,
         p.network as nw, p.conn_pct::float8 as cpct, p.conn_share::float8 as cshare,
         lv.policy, s.bp_mult::float8 as bpm, s.markup_mult::float8 as mkm, s.lo2::float8 as lo, s.hi2::float8 as hi,
         s.follow_gap::float8 as gap, lv.ob, lv.saver_days, lv.fare_min::float8 as fmin, lv.fare_max::float8 as fmax, lv.infl,
         c.seats_e * (1 + lv.ob * ns.e) as cap_e, c.seats_b * (1 + lv.ob * ns.b) as cap_b,
         ns.e as nse, ns.b as nsb,   -- no-shows expected (share of bookings), economy and business
         (x.bk_be + x.bk_l + x.bk_u)::float8 as s_e, x.bk_b::float8 as s_b, x.bk_cx::float8 as s_cx, x.listed,
         -- utilities apart from the fare (as the first engine's), per traveller type
         g.seg_biz_a - g.seg_biz_price * ax.d_biz + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ube,
         g.seg_biz_a + g.seg_biz_cabin_a + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_b * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ubb,
         g.seg_lei_a - g.seg_lei_price * ax.d_lei + g.seg_lei_freq * ln(1 + c.trips / 7) + g.seg_lei_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_lei_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ule,
         g.seg_bud_a - g.seg_bud_price * ax.d_bud + g.seg_bud_freq * ln(1 + c.trips / 7) + g.seg_bud_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_bud_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as uue,
         -- fares and bid prices carried from last week (a new flight week starts at the reference fare)
         coalesce(x.price_e, round(m.ref_fare * coalesce(rw.fare_index, 1)))::float8 as ps,
         coalesce(x.price_f, round(m.ref_fare * coalesce(rw.fare_index, 1) * (1 + v_fp)))::float8 as pf,
         coalesce(x.price_b, round(m.ref_fare * coalesce(rw.fare_index, 1) * g.biz_fare_mult))::float8 as pb,
         0::float8 as bpe, 0::float8 as bpb, true as sopen,
         greatest(0, c.seats_e * (1 + lv.ob * ns.e) - (x.bk_be + x.bk_l + x.bk_u))::float8 as re,
         greatest(0, c.seats_b * (1 + lv.ob * ns.b) - x.bk_b)::float8 as rb,
         0::float8 as xbs, 0::float8 as xbf, 0::float8 as xbb, 0::float8 as xls, 0::float8 as xlf, 0::float8 as xus, 0::float8 as xuf,
         -- this week's bookings and money, by traveller type and product (cxb, cxl, cxu: connections)
         0::float8 as g_bs, 0::float8 as g_bf, 0::float8 as g_bb, 0::float8 as g_ls, 0::float8 as g_lf, 0::float8 as g_us, 0::float8 as g_uf,
         0::float8 as g_cxb, 0::float8 as g_cxl, 0::float8 as g_cxu,
         0::float8 as rev_e, 0::float8 as rev_f, 0::float8 as rev_b, 0::float8 as rev_cx, 0::float8 as lost, 0::float8 as exp_e,
         -- far flight weeks sell all of this week's travellers on its first day (1 = a day's seventh, 7 = the whole week)
         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw,
         -- 0057: the market's own price sensitivity (truth), autopilot's estimate of it, and its forecast against the
         -- market's expected travellers (1: it knows them)
         tp.psx, game.ap_psb(zz.zc, g.ap_ps_weeks, g.ap_ps_floor, coalesce(kn.flown, 0), tp.psx) as psb,
         case when zz.z > 0 then exp(greatest(-3, least(3,
                game.ap_lvl(zz.zc, g.ap_obs_sd, coalesce(kn.flown, 0), coalesce(kn.prior_err, 0), coalesce(kn.prior_sd, 0), coalesce(kn.obs_sum, 0))
                + game.ap_eps(zz.z, g.ap_fc_week_sd, x.route_id, x.week)))) else 1 end::float8 as fcm,
         zz.zc * least(1, greatest(0, coalesce(g.ap_rival_lag, 0))) as lagw,   -- the share of rivals' moves in a week it sees late
         null::float8 as xb0, null::float8 as xl0, null::float8 as xu0,   -- its own offer when the week's selling began
         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot,         -- money lost this week, by cause (game.rm_price)
         lv.plist                                                         -- 0058: on the price list (one fare for the whole sale)
    from public.route_weeks x
    join pg_temp._cap c on c.route_id = x.route_id and c.week = x.week
    join public.route_plans p on p.route_id = x.route_id
    join public.markets m on m.a = c.a and m.b = c.b
    join public.airlines al on al.id = x.airline_id
    join ax on ax.airline_id = x.airline_id
    left join public.pos_options po on po.key = p.sell_where and m.intl
    left join public.airline_rm net on net.airline_id = x.airline_id
    left join public.route_week_plans wp on wp.route_id = x.route_id and wp.week = x.week
    left join public.bot_airlines ba on al.is_ai and ba.code = al.code
    left join pg_temp._ev2 ev on ev.a = c.a and ev.b = c.b and ev.week = c.week
    join pg_temp._ps tp on tp.a = c.a and tp.b = c.b
    left join game.route_knowledge kn on kn.route_id = x.route_id
    cross join lateral (select case when al.is_ai then v_zb else v_z end as z, least(1, case when al.is_ai then v_zb else v_z end) as zc) zz
    cross join lateral (select exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2))) as v) mf
    cross join lateral (select
        coalesce(wp.policy,
                 case when al.is_ai and ev.a is not null and greatest(ev.fb, ev.fl, ev.fu) > 1.05 then 'top' end,   -- festival weeks
                 p.strategy) as policy,
        game.param('rm_ob_' || coalesce(wp.overbook, p.overbook, net.overbook, 'standard'))::float8 as ob,
        -- 0058: Saver sold to the last day (0) is written as -7 days, so it is on sale through the flight week itself
        (select case when s.d <= 0 then -7 else s.d end
           from (select coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as d) s) as saver_days,
        coalesce(net.pricing, 'autopilot') = 'list' and not al.is_ai as plist,
        wp.fare_min, wp.fare_max, 1 + coalesce(wp.demand_pct, 0) / 100.0 as infl) lv
    join public.rm_strategies s on s.key = lv.policy
    cross join lateral (select
        (m.n_biz * g.noshow_biz + m.n_lei * g.noshow_lei + m.n_bud * g.noshow_bud) / nullif(m.n_biz + m.n_lei + m.n_bud, 0) * mf.v as e,
        g.noshow_biz * mf.v as b) ns
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null;
  create index on pg_temp._r2 (route_id, week);
  create index on pg_temp._r2 (a, b, week);

  -- each market and flight week: this week's travellers by type (with the week's swing, gems and the early tail), the
  -- whole week's travellers the airlines expect (season, growth and festivals; not the swing or gems), and the outside
  -- airlines on markets beyond the home region
  drop table if exists pg_temp._m2;
  create temp table _m2 on commit drop as
  with mk as (
    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening
      from pg_temp._r2 r group by r.a, r.b, r.week),
  sf as (
    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, m.n_biz::float8 as nb, m.n_lei::float8 as nl, m.n_bud::float8 as nu,
           m.km::float8 as km, s.biz, s.lei, s.bud,
           power(1 + case when mk.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, ((mk.week - 1) * 7 + 3) / 364.0)
             * rw.demand_scale as grow
      from mk join public.markets m on m.a = mk.a and m.b = mk.b
      join public.season_factors s
        on s.month = ((g.season_start_month::int - 1 + ((((mk.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1)
  select sf.a, sf.b, sf.week, sf.n, sf.intl, sf.opening, sf.km,
         7 * sf.nb * sf.biz * coalesce(ev.fb, 1) * sf.grow as tb,
         7 * sf.nl * sf.lei * coalesce(ev.fl, 1) * sf.grow as tl,
         7 * sf.nu * sf.bud * coalesce(ev.fu, 1) * sf.grow as tu,
         least(0.9, case when sf.intl then v_ei else v_ed end + case when ev.a is not null then v_ee else 0 end) as th,
         coalesce(gm.fb, 1) as gb, coalesce(gm.fl, 1) as gl, coalesce(gm.fu, 1) as gu,
         exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || sf.a || sf.b || sf.week) - g.demand_noise_sd ^ 2 / 14))) as nz,
         0::float8 as ab, 0::float8 as al, 0::float8 as au,
         0::float8 as ob_, 0::float8 as ol, 0::float8 as ou,   -- outside airlines' attraction (fixed for the week)
         0::float8 as cb_, 0::float8 as cl, 0::float8 as cu,   -- connections' attraction (set each day)
         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut, -- everything's attraction on the market this day
         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0   -- 0057: and when the week's selling began
    from sf
    join pg_temp._ps tps on tps.a = sf.a and tps.b = sf.b
    left join pg_temp._ev2 ev on ev.a = sf.a and ev.b = sf.b and ev.week = sf.week
    left join (
      select q.a, q.b, r.week,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_biz)))))) as fb, exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_lei)))))) as fl,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_bud)))))) as fu
        from (select distinct a, b from pg_temp._r2) q
        join public.airports pa on pa.iata = q.a
        join public.airports pb on pb.iata = q.b
        join game.gem_rows(p_world, v_w, v_w + v_h - 1) r
          on (r.scope = 'airport' and r.a in (q.a, q.b)) or (r.scope = 'pair' and r.a = q.a and r.b = q.b)
          or (r.scope = 'country' and ((pa.country = r.country and pb.home = v_region) or (pb.country = r.country and pa.home = v_region)))
       group by q.a, q.b, r.week) gm on gm.a = sf.a and gm.b = sf.b and gm.week = sf.week;
  create index on pg_temp._m2 (a, b, week);
  -- airlines outside the world (as the first engine): every seat they need
  update pg_temp._m2 q set
    ob_ = game.sell_x(g.seg_biz_a - g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_biz else 0 end)
            + g.seg_biz_freq * ln(1 + g.outside_freq) + g.seg_biz_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_biz_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ol = game.sell_x(g.seg_lei_a - g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_lei else 0 end)
            + g.seg_lei_freq * ln(1 + g.outside_freq) + g.seg_lei_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_lei_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ou = game.sell_x(g.seg_bud_a - g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_bud else 0 end)
            + g.seg_bud_freq * ln(1 + g.outside_freq) + g.seg_bud_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_bud_brand * (g.outside_brand - 50) / 50, g.nest_lambda)
    from public.airports pa, public.airports pb
   where pa.iata = q.a and pb.iata = q.b and g.outside_on > 0
     and pa.home is distinct from v_region and pb.home is distinct from v_region;

end $function$;

-- game.rm_price
CREATE OR REPLACE FUNCTION game.rm_price(p_t integer, p_all boolean, p_wide boolean DEFAULT NULL::boolean)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_lag float8 := 0;   -- 0057
begin
  select * into g from pg_temp._g;
  -- 0057: on the days after a week's first, autopilot sees a share of its rivals' offers (r.lagw) as they stood
  -- when the week's selling began
  if not p_all then v_lag := 1; end if;
  -- the state of each flight week now: the rest of this week's travellers, the chance to fly, its shares, the price
  -- sensitivity of each traveller type, and the lowest rival economy fare that week
  drop table if exists pg_temp._st;
  create temp table _st on commit drop as
  select r.route_id, r.week, c.band as cb, r.ref, r.ps, r.pb, r.re, r.rb,
         -- (a flight week opening on its market also has everyone who would have booked by now: the airlines know it)
         (1 - p_t / 7.0) * q.tb * (c.b + case when q.opening then c.pb else 0 end) * r.infl * r.fcm as nb,   -- 0057: as autopilot believes them
         (1 - p_t / 7.0) * q.tl * ((1 - q.th) * (c.l + case when q.opening then c.pl else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nl,
         (1 - p_t / 7.0) * q.tu * ((1 - q.th) * (c.u + case when q.opening then c.pu else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nu,
         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,
         -- 0057: the market as autopilot sees it, and the same figures with the rivals as they are this morning
         v.sbt, v.slt, v.sut, yn.pb as fbn, yn.pl as fln, yn.pu as fun, yn.sb as sbn, yn.sl as sln, yn.su as sun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sb * (1 - g.nest_lambda * (1 - yn.pb))) as kbn,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sl * (1 - g.nest_lambda * (1 - yn.pl))) as kln,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.su * (1 - g.nest_lambda * (1 - yn.pu))) as kun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sb * (1 - g.nest_lambda * (1 - y.pb))) as kb,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sl * (1 - g.nest_lambda * (1 - y.pl))) as kl,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.su * (1 - g.nest_lambda * (1 - y.pu))) as ku,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * (1 - g.nest_lambda * (1 - y.pb))) as kbb
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    join pg_temp._c2 c on c.n = r.n
    -- 0057: the market as autopilot sees it: its own offer now, its rivals' partly as the week began
    cross join lateral (select
        case when v_lag * r.lagw > 0 and q.sbt0 is not null then greatest(0, q.sbt + v_lag * r.lagw * ((q.sbt0 - r.xb0) - (q.sbt - (r.xbs + r.xbf + r.xbb)))) else q.sbt end as sbt,
        case when v_lag * r.lagw > 0 and q.slt0 is not null then greatest(0, q.slt + v_lag * r.lagw * ((q.slt0 - r.xl0) - (q.slt - (r.xls + r.xlf)))) else q.slt end as slt,
        case when v_lag * r.lagw > 0 and q.sut0 is not null then greatest(0, q.sut + v_lag * r.lagw * ((q.sut0 - r.xu0) - (q.sut - (r.xus + r.xuf)))) else q.sut end as sut) v
    cross join lateral (select
        coalesce(power(v.sbt, g.nest_lambda) / (1 + power(v.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(v.slt, g.nest_lambda) / (1 + power(v.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(v.sut, g.nest_lambda) / (1 + power(v.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(v.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(v.sbt, 0), 0) as sbb,
        coalesce((r.xls + r.xlf) / nullif(v.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(v.sut, 0), 0) as su) y
    cross join lateral (select
        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb,
        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) yn
    cross join lateral (select min(case when o.sopen then o.ps else o.pf end) as lo from pg_temp._r2 o
                         where o.a = r.a and o.b = r.b and o.week = r.week and o.airline_id <> r.airline_id) lo
   where p_all or r.dw = 1;
  create index on pg_temp._st (route_id, week);

  -- each band's expected bookings at today's fares, how fast they fall with the fare, and c = its demand at cost plus
  -- its markup before the bid price
  update pg_temp._b2 b set e = z.e, k = z.k, eb = z.eb, kb = z.kb,
         ce = case when z.k > 0 then z.e * exp(greatest(-300, least(300, -z.k * (v_pc * z.ref + 1 / z.k - z.ps)))) else 0 end,
         cbz = case when z.kb > 0 then z.eb * exp(greatest(-300, least(300, -z.kb * (v_pc * z.ref * g.biz_fare_mult + 1 / z.kb - z.pb)))) else 0 end
    from (select y.route_id, y.week, y.band, y.ref, y.ps, y.pb, y.e, case when y.e > 1e-9 then y.ke / y.e else 0 end as k,
                 y.eb, case when y.eb > 1e-9 then y.kz / y.eb else 0 end as kb
            from (select b0.route_id, b0.week, b0.band, s.ref, s.ps, s.pb,
                         v.rb * s.fb * s.sb + v.rl * s.fl * s.sl + v.ru * s.fu * s.su as e,
                         v.rb * s.fb * s.sb * s.kb + v.rl * s.fl * s.sl * s.kl + v.ru * s.fu * s.su * s.ku as ke,
                         v.rb * s.fb * s.sbb as eb, v.rb * s.fb * s.sbb * s.kbb as kz
                    from pg_temp._b2 b0 join pg_temp._st s on s.route_id = b0.route_id and s.week = b0.week
                    cross join lateral (select b0.rb + case when s.cb = b0.band then s.nb else 0 end as rb,
                                               b0.rl + case when s.cb = b0.band then s.nl else 0 end as rl,
                                               b0.ru + case when s.cb = b0.band then s.nu else 0 end as ru) v) y) z
   where z.route_id = b.route_id and z.week = b.week and z.band = b.band;

  -- the bid prices: a one-band estimate, then two Newton steps (zero while the demand fits the seats left)
  drop table if exists pg_temp._bp;
  create temp table _bp on commit drop as
  select s.route_id, s.week, s.re, s.rb,
         case when z.ce > s.re + 0.5 and z.ke > 0 then ln(z.ce / greatest(s.re, 0.5)) / (z.ke / z.ce) else 0 end as bpe,
         case when z.cb > s.rb + 0.5 and z.kb > 0 then ln(z.cb / greatest(s.rb, 0.5)) / (z.kb / z.cb) else 0 end as bpb
    from pg_temp._st s
    join (select route_id, week, sum(ce) as ce, sum(k * ce) as ke, sum(cbz) as cb, sum(kb * cbz) as kb
            from pg_temp._b2 group by route_id, week) z on z.route_id = s.route_id and z.week = s.week;
  for i in 1..2 loop
    drop table if exists pg_temp._bq;
    create temp table _bq on commit drop as
    select p.route_id, p.week, p.re, p.rb,
           greatest(0, case when z.de < 0 and (p.bpe > 0 or z.fe > p.re + 0.5) then p.bpe - (z.fe - p.re) / z.de else p.bpe end) as bpe,
           greatest(0, case when z.db < 0 and (p.bpb > 0 or z.fb > p.rb + 0.5) then p.bpb - (z.fb - p.rb) / z.db else p.bpb end) as bpb
      from pg_temp._bp p
      join (select b.route_id, b.week, sum(b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as fe, -sum(b.k * b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as de,
                   sum(b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as fb, -sum(b.kb * b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as db
              from pg_temp._b2 b join pg_temp._bp p0 on p0.route_id = b.route_id and p0.week = b.week
             group by b.route_id, b.week) z on z.route_id = p.route_id and z.week = p.week;
    drop table pg_temp._bp;
    alter table pg_temp._bq rename to _bp;
  end loop;

  -- the fare that earns most from this week's travellers, given the bid price: (fare - cost - policy x bid price) x the
  -- travellers it sells to, by the nested logit with the airline's own fare moved and the rivals' held (Saver and Flexi
  -- move together; business cabin apart). A coarse grid, then a fine one around the best. Solving it this way, rather
  -- than taking 1 / sensitivity at today's share, keeps a fare from swinging between the policy's bounds day to day.
  drop table if exists pg_temp._g0;
  create temp table _g0 on commit drop as
    select r.route_id, r.week, r.ref / r.psb as ref, r.rp, r.ps as p0, r.pb as q0,   -- 0057: ref here only scales the sensitivity
           v_pc * r.ref + r.bpm * p.bpe as c0, v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb as d0,
           s.nb, s.nl, s.nu, r.xbs + r.xbf as xb, r.xls + r.xlf as xl, r.xus + r.xuf as xu, r.xbb as xz, s.sbt, s.slt, s.sut
      from pg_temp._r2 r
      join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
      join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
      join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
     where s.nb + s.nl + s.nu > 1e-9;
  create index on pg_temp._g0 (route_id, week);
  analyze pg_temp._g0;
  -- economy: fares from 0.25 to 3.25 times the reference on a week's first day, within 25% of the fare on the days after
  -- (business cabin: the same on its own fare), then 0.02 steps around the best
  drop table if exists pg_temp._g1;
  create temp table _g1 on commit drop as
  select e.route_id, e.week, e.m, z.m as mz
    from (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.p0 / b0.rp * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
           where b0.xb + b0.xl + b0.xu > 0
           order by b0.route_id, b0.week, (k.m * b0.rp - b0.c0) * t.d desc) e
    full join (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.q0 / (b0.rp * g.biz_fare_mult) * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
           where b0.xz > 0
           order by b0.route_id, b0.week, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d desc) z on z.route_id = e.route_id and z.week = e.week;
  create index on pg_temp._g1 (route_id, week);
  analyze pg_temp._g1;
  drop table if exists pg_temp._gm;
  create temp table _gm on commit drop as
  select b0.route_id, b0.week, e.m, e.gain, z.m as mz, z.gain as gz
    from pg_temp._g0 b0
    left join lateral (select k.m, (k.m * b0.rp - b0.c0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.m + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.m is not null
                        order by 2 desc limit 1) e on true
    left join lateral (select k.m, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.mz + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.mz is not null
                        order by 2 desc limit 1) z on true;
  create index on pg_temp._gm (route_id, week);

  -- fares now: the fare that earns most (the last fare's own markup when nobody is expected), scaled by the policy
  drop table if exists pg_temp._np;
  create temp table _np on commit drop as
  select r.route_id, r.week, p.bpe, p.bpb, f.ps, round((f.ps + v_fp * r.rp) / 10) * 10 as pf,
         round(least(r.hi * r.rp * g.biz_fare_mult, greatest(r.lo * r.rp * g.biz_fare_mult,
           v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb
             + r.mkm * case when gm.gz > 0 then greatest(0, gm.mz * r.rp * g.biz_fare_mult - (v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb))
                            else greatest(0, r.pb - v_pc * r.ref * g.biz_fare_mult - r.bpm * p.bpb) end)) / 10) * 10 as pb
    from pg_temp._r2 r
    join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
    join pg_temp._b2 cb on cb.route_id = r.route_id and cb.week = r.week and cb.band = s.cb
    join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
    left join pg_temp._gm gm on gm.route_id = r.route_id and gm.week = r.week
    -- within the policy's bounds; the week's own floor and ceiling (the player's) over them (a floor counts up to 10x the
    -- reference fare)
    cross join lateral (select round(least(coalesce(r.fmax, 1e12), greatest(least(coalesce(r.fmin, 0), 10 * r.rp), least(r.hi * r.rp, greatest(r.lo * r.rp,
                    case when r.policy = 'follow' and s.lo is not null
                         then greatest(v_pc * r.ref + p.bpe, s.lo * (1 + r.gap))
                         else v_pc * r.ref + r.bpm * p.bpe + r.mkm * case when gm.gain > 0 then greatest(0, gm.m * r.rp - (v_pc * r.ref + r.bpm * p.bpe))
                                                                         else greatest(0, r.ps - v_pc * r.ref - r.bpm * p.bpe) end end)))) / 10) * 10 as ps) f;
  -- 0058: an airline on its price list sells at the reference fare, at the world's fare level, whatever the search says
  update pg_temp._np n set ps = round(r.rp / 10) * 10, pf = round((round(r.rp / 10) * 10 + v_fp * r.rp) / 10) * 10,
         pb = round(r.rp * g.biz_fare_mult / 10) * 10
    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.plist;
  -- the new fares, and (0057) the money each leaves behind, by cause, for the score (economy). Against the fare the
  -- same rule would set with the market's own price sensitivity (dp), the rivals' offers of this morning (dr), and
  -- no selling way, price list or hand limit (dx). The loss is about half the fare error squared, times how fast
  -- travellers fall away, times the travellers the step sells to; it is shared by how far each moved the fare.
  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb,
         l_ps = r.l_ps + coalesce(c.loss * abs(c.dp) / c.tot, 0), l_rv = r.l_rv + coalesce(c.loss * abs(c.dr) / c.tot, 0),
         l_ot = r.l_ot + coalesce(c.loss * abs(c.dx) / c.tot, 0)
    from pg_temp._np n
    left join (select s.route_id, s.week, d.dp, d.dr, d.dx, abs(d.dp) + abs(d.dr) + abs(d.dx) as tot,
                 0.5 * (e.kes / e.es) * (r0.psx / r0.psb) * (e.es / r0.fcm) * case when r0.dw = 1 then 1.0 / greatest(1, 7 - p_t) else 1 end
                   * (d.dp + d.dr + d.dx) ^ 2 * r0.fxm as loss
            from pg_temp._st s
            join pg_temp._r2 r0 on r0.route_id = s.route_id and r0.week = s.week
            join pg_temp._np n0 on n0.route_id = s.route_id and n0.week = s.week
            join pg_temp._bp p on p.route_id = s.route_id and p.week = s.week
            join pg_temp._gm gm on gm.route_id = s.route_id and gm.week = s.week
            cross join lateral (select
                s.nb * s.fb * s.sb + s.nl * s.fl * s.sl + s.nu * s.fu * s.su as es,
                s.nb * s.fb * s.sb * s.kb + s.nl * s.fl * s.sl * s.kl + s.nu * s.fu * s.su * s.ku as kes,
                s.nb * s.fbn * s.sbn + s.nl * s.fln * s.sln + s.nu * s.fun * s.sun as en,
                s.nb * s.fbn * s.sbn * s.kbn + s.nl * s.fln * s.sln * s.kln + s.nu * s.fun * s.sun * s.kun as ken,
                greatest(0, gm.m * r0.rp - (v_pc * r0.ref + r0.bpm * p.bpe)) as mk) e
            cross join lateral (select
                e.mk * (1 - r0.psb / r0.psx) as dp,
                case when e.en > 1e-9 and e.ken > 0 and e.es > 1e-9 then e.mk * (1 - (e.kes / e.es) / (e.ken / e.en)) else 0 end as dr,
                n0.ps - (gm.m * r0.rp + (1 - r0.bpm) * p.bpe) as dx) d
           where gm.gain > 0 and e.es > 1e-9 and e.kes > 0) c on c.route_id = n.route_id and c.week = n.week and c.tot > 0
   where n.route_id = r.route_id and n.week = r.week;

end $function$;

-- game.rm_attract
CREATE OR REPLACE FUNCTION game.rm_attract()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_fxb float8 := game.param('rm_flex_biz')::float8;
  v_fxl float8 := game.param('rm_flex_lei')::float8;
  v_fxu float8 := game.param('rm_flex_bud')::float8;
  v_mu float8 := greatest(0.01, game.param('rm_fare_nest'))::float8;
begin
  select * into g from pg_temp._g;
  update pg_temp._r2 r set
    xbs = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.bs, u.bf, r.sopen, v_mu)) else 0 end,
    xbf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.bs, u.bf, r.sopen, v_mu) else 0 end,
    xbb = case when r.sb > 0 and r.rb > 0.5 then game.sell_x(r.ubb - (g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult) * r.psx + g.seg_biz_price * (1 - r.psx)), g.nest_lambda) else 0 end,
    xls = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.ls, u.lf, r.sopen, v_mu)) else 0 end,
    xlf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.ls, u.lf, r.sopen, v_mu) else 0 end,
    xus = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.us, u.uf, r.sopen, v_mu)) else 0 end,
    xuf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.us, u.uf, r.sopen, v_mu) else 0 end
    from (select route_id, week,
                 -- 0057: with the market's own price sensitivity
                 ube - (g.seg_biz_price * ps / ref * psx + g.seg_biz_price * (1 - psx)) as bs, ube - g.seg_biz_price * (pf / ref * psx + (1 - psx) - v_fxb) as bf,
                 ule - (g.seg_lei_price * ps / ref * psx + g.seg_lei_price * (1 - psx)) as ls, ule - g.seg_lei_price * (pf / ref * psx + (1 - psx) - v_fxl) as lf,
                 uue - (g.seg_bud_price * ps / ref * psx + g.seg_bud_price * (1 - psx)) as us, uue - g.seg_bud_price * (pf / ref * psx + (1 - psx) - v_fxu) as uf
            from pg_temp._r2) u
   where u.route_id = r.route_id and u.week = r.week;
  update pg_temp._m2 q set sbt = s.xb + q.cb_ + q.ob_, slt = s.xl + q.cl + q.ol, sut = s.xu + q.cu + q.ou
    from (select a, b, week, sum(xbs + xbf + xbb) as xb, sum(xls + xlf) as xl, sum(xus + xuf) as xu from pg_temp._r2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)
  if exists (select 1 from pg_temp._r2 where lagw > 0 and xb0 is null) then   -- 0058: only when some airline sees its rivals late
    update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;
    update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;
  end if;
end $function$;

-- public.set_rm_network
CREATE OR REPLACE FUNCTION public.set_rm_network(p_airline uuid, p_policy text DEFAULT NULL::text, p_overbook text DEFAULT NULL::text, p_saver_days integer DEFAULT NULL::integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_policy is not null and not exists (select 1 from public.rm_strategies where key = p_policy) then
    raise exception 'Choose Fill every seat, Balanced, Top fares or Follow the market'; end if;
  if p_overbook is not null and p_overbook not in ('off', 'careful', 'standard', 'aggressive') then
    raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
  if p_saver_days is not null and p_saver_days not in (0, 3, 7, 14, 21) then   -- 0058: 0 = sold to the last day
    raise exception 'Saver can stay on sale to the last day, or close 21, 14, 7 or 3 days before departure'; end if;
  insert into public.airline_rm (airline_id, policy, overbook, saver_days)
  values (p_airline, coalesce(p_policy, 'balanced'), coalesce(p_overbook, 'standard'), coalesce(p_saver_days, 7))
  on conflict (airline_id) do update
    set policy = coalesce(p_policy, public.airline_rm.policy), overbook = coalesce(p_overbook, public.airline_rm.overbook),
        saver_days = coalesce(p_saver_days, public.airline_rm.saver_days);
  if p_policy is not null then
    update public.route_plans pl set strategy = p_policy
      from public.routes r where r.id = pl.route_id and r.airline_id = p_airline and r.status = 'open';
  end if;
end $function$;
