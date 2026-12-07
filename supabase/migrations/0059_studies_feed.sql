-- Migration 0059 (spec 14.47; the pricing rebuild of section 21, stage 2, second merge).
-- 1. A route study is what autopilot knows of a market. Its figure for the travellers, and how sure it is (a quick
--    study +-35%, a full one +-12%), is kept per airline and city pair (game.market_knowledge). A route opened on the
--    pair starts from it; a route already flying takes it when it is surer than its own first guess (game.rm_know).
-- 2. public.markets_seen(airline, airports) gives each market as that airline's autopilot sees it: the distance and
--    the reference fare as they are, the travellers as its estimate with the range it could be off by, and where the
--    estimate comes from (a guess, a quick or full study, its own flown weeks). The app reads this, and the markets
--    table itself is for admins only from here (section 21: the truth must stop being public).
-- WHAT CHANGES FOR PLAYERS: nothing while autopilot's knowledge is switched off (0057: autopilot_skill 1), because an
-- autopilot that knows everything sees the truth. Switched on, the app shows estimates with ranges, and a study
-- narrows them and moves autopilot's forecast. The traveller types' price values in game_params stay readable until
-- the screens that use them go (stage 3).

create table game.market_knowledge (
  airline_id uuid not null references public.airlines on delete cascade,
  a text not null, b text not null,
  src text not null check (src in ('quick', 'full')),
  err float8 not null,          -- the study's travellers against the truth (log)
  sd float8 not null,           -- how unsure it is (log sd): half the study's width
  game_day int not null,
  primary key (airline_id, a, b)
);
revoke all on game.market_knowledge from public, anon, authenticated;

-- a record for every route of the world that has none: from the airline's study of the pair when it has one, else a
-- rough guess (the same guess markets_seen shows before the route opens); and a study bought since replaces a less
-- sure first guess
create or replace function game.rm_know(p_world uuid, p_day int) returns void language plpgsql set search_path to '' as $$
declare v_w int := game.week_of(p_day); v_sd float8 := coalesce((game.params_for(p_world) ->> 'ap_prior_sd')::float8, 0);
begin
  insert into game.route_knowledge (route_id, since_week, flown, prior_src, prior_err, prior_sd)
  select r.id, v_w, greatest(0, v_w - game.week_of(r.first_flight_day)), coalesce(k.src, 'none'),
         coalesce(k.err, v_sd * game.hash_normal('lv:' || r.airline_id::text || least(r.origin, r.dest) || greatest(r.origin, r.dest))),
         coalesce(k.sd, v_sd)
    from public.routes r
    left join game.market_knowledge k on k.airline_id = r.airline_id and k.a = least(r.origin, r.dest) and k.b = greatest(r.origin, r.dest)
   where r.world_id = p_world and not exists (select 1 from game.route_knowledge x where x.route_id = r.id);
  update game.route_knowledge rk set prior_src = k.src, prior_err = k.err, prior_sd = k.sd
    from public.routes r
    join game.market_knowledge k on k.airline_id = r.airline_id and k.a = least(r.origin, r.dest) and k.b = greatest(r.origin, r.dest)
   where r.id = rk.route_id and r.world_id = p_world and k.sd < rk.prior_sd;
end $$;
revoke all on function game.rm_know(uuid, int) from public, anon, authenticated;

-- each market touching the given airports, as the airline's autopilot sees it
create or replace function public.markets_seen(p_airline uuid, p_airports text[]) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; j jsonb; v_z float8; v_zc float8; v_so float8; v_s0 float8; v_reg text; v_out jsonb;
  v_sb float8; v_sl float8; v_su float8;
begin
  select * into a from public.airlines where id = p_airline;
  if not found or not (a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin)) then
    raise exception 'Not your airline'; end if;
  j := game.params_for(a.world_id);
  v_z := game.ap_z(case when a.is_ai then coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8) else (j ->> 'autopilot_skill')::float8 end,
                   (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8);
  v_zc := least(1, v_z); v_so := (j ->> 'ap_obs_sd')::float8; v_s0 := coalesce((j ->> 'ap_prior_sd')::float8, 0);
  v_reg := game.world_region(a.world_id);
  -- the region's usual mix of travellers: what autopilot assumes until a full study or its own flights say otherwise
  select sum(m.n_biz) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0), sum(m.n_lei) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0),
         sum(m.n_bud) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0)
    into v_sb, v_sl, v_su from public.markets m where m.zone = v_reg;
  select coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object(
           'n_biz', case when v_zc = 0 then m.n_biz when e.mix then m.n_biz * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_biz / t.tot + v_zc * v_sb) end,
           'n_lei', case when v_zc = 0 then m.n_lei when e.mix then m.n_lei * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_lei / t.tot + v_zc * v_sl) end,
           'n_bud', case when v_zc = 0 then m.n_bud when e.mix then m.n_bud * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_bud / t.tot + v_zc * v_su) end,
           'est_lo', t.tot * e.mult * exp(-2 * v_zc * e.sd), 'est_hi', t.tot * e.mult * exp(2 * v_zc * e.sd), 'est_src', e.src)), '[]'::jsonb)
    into v_out
    from public.markets m
    cross join lateral (select greatest(1e-9, (m.n_biz + m.n_lei + m.n_bud)::float8) as tot) t
    left join lateral (select rk.* from public.routes r join game.route_knowledge rk on rk.route_id = r.id
                        where r.airline_id = p_airline and r.status = 'open' and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b
                        limit 1) rk on true
    left join game.market_knowledge mk on mk.airline_id = p_airline and mk.a = m.a and mk.b = m.b
    cross join lateral (select
        case when v_zc = 0 then 1
             when rk.route_id is not null then exp(greatest(-3, least(3, game.ap_lvl(v_zc, v_so, rk.flown, rk.prior_err, rk.prior_sd, rk.obs_sum))))
             when mk.airline_id is not null then exp(greatest(-3, least(3, v_zc * mk.err)))
             else exp(greatest(-3, least(3, v_zc * v_s0 * game.hash_normal('lv:' || p_airline::text || m.a || m.b)))) end::float8 as mult,
        case when rk.route_id is not null then case when rk.flown > 0 and coalesce(v_so, 0) > 0 and rk.prior_sd > 0
                                                      then 1 / sqrt(1 / rk.prior_sd ^ 2 + rk.flown / v_so ^ 2) else rk.prior_sd end
             when mk.airline_id is not null then mk.sd else v_s0 end::float8 as sd,
        case when v_zc = 0 then 'known' when rk.route_id is not null and rk.flown > 0 then 'flown' when rk.route_id is not null then rk.prior_src
             when mk.airline_id is not null then mk.src else 'none' end as src,
        coalesce(rk.prior_src, mk.src) = 'full' or coalesce(rk.flown, 0) >= 13 as mix) e
   where m.a = any(p_airports) or m.b = any(p_airports);
  return v_out;
end $$;
revoke all on function public.markets_seen(uuid, text[]) from public, anon;
grant execute on function public.markets_seen(uuid, text[]) to authenticated, service_role;

-- the table itself: admins only (the data bank, and the server)
drop policy if exists read_all on public.markets;
create policy read_admin on public.markets for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- public.route_study
CREATE OR REPLACE FUNCTION public.route_study(p_airline uuid, p_a text, p_b text, p_depth text DEFAULT 'quick'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype; m public.markets%rowtype; s public.route_studies%rowtype;
  v_day int; v_w numeric; v_cost numeric; v_e numeric; v_ek numeric;   -- 0059: v_ek, the error of its travellers figure
  v_fly numeric; v_turn numeric; v_seats numeric; v_days int; v_grow numeric; v_untap numeric; v_block numeric;
  v_sb numeric; v_sl numeric; v_su numeric;
  v_g1 int; v_g2 int; v_gmax float8; v_gmin float8; v_gids bigint[]; v_gpk float8;   -- 0041
begin
  rw := game.actor(p_airline); v_day := rw.game_day + 1;
  if p_depth is null or p_depth not in ('quick', 'full') then raise exception 'A study is quick or full'; end if;
  select * into m from public.markets where a = least(upper(p_a), upper(p_b)) and b = greatest(upper(p_a), upper(p_b));
  if not found or not exists (select 1 from public.airports x where x.iata in (m.a, m.b) and x.home = game.world_region(rw.id)) then
    raise exception 'There is no market between % and %', p_a, p_b;
  end if;
  v_cost := game.param('study_' || p_depth || '_inr');
  v_w := game.param('study_' || p_depth || '_width');
  perform game.book(p_airline, v_day, -v_cost, 'study',
                    format('%s route study, %s-%s', initcap(p_depth), m.a, m.b), -v_cost);

  select sum(d.pax_econ + d.pax_biz), sum(d.spill), sum(d.seats_econ + d.seats_biz), count(distinct d.game_day)
    into v_fly, v_turn, v_seats, v_days
    from public.routes r join public.route_daily d on d.route_id = r.id and d.game_day > rw.game_day - 28
   where r.world_id = rw.id and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;

  s.airline_id := p_airline; s.world_id := rw.id; s.a := m.a; s.b := m.b; s.game_day := v_day; s.depth := p_depth;
  select count(distinct r.airline_id) into s.carriers from public.routes r
   where r.world_id = rw.id and r.status = 'open' and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b
     and exists (select 1 from public.rotations ro where ro.route_id = r.id);

  -- each figure gets its own error, then the range around it
  if coalesce(v_fly, 0) > 0 then
    v_e := greatest(0.3, 1 + v_w / 2 * game.rand_normal()); v_ek := v_e;
    s.flying_lo := round(v_fly / v_days / 2 * v_e * (1 - v_w)); s.flying_hi := round(v_fly / v_days / 2 * v_e * (1 + v_w));
    v_e := greatest(0.3, 1 + v_w / 2 * game.rand_normal());
    s.turned_lo := round(v_turn / v_days / 2 * v_e * (1 - v_w)); s.turned_hi := round(v_turn / v_days / 2 * v_e * (1 + v_w));
    v_e := greatest(0.3, 1 + v_w / 4 * game.rand_normal());
    s.lf_lo := round(least(1, v_fly / v_seats * v_e * (1 - v_w / 2)), 3); s.lf_hi := round(least(1, v_fly / v_seats * v_e * (1 + v_w / 2)), 3);
  else
    -- one airline, two round trips a day, reference fare, standard A320neo cabin: P(fly) = e^U / (1 + e^U) per segment
    v_grow := power(1 + game.wparam(rw.id, case when m.intl then 'growth_year_intl' else 'growth_year' end), (v_day - 1) / 364.0) * rw.demand_scale;
    v_block := m.km / 830.0 + 0.7;
    select f.biz, f.lei, f.bud into v_sb, v_sl, v_su from public.season_factors f
     where f.month = ((game.param('season_start_month')::int - 1 + (((v_day - 1) % 364) * 12) / 364) % 12) + 1;
    select sum(n * exp(u) / (1 + exp(u))) into v_untap from (values
      (m.n_biz * v_sb, game.param('seg_biz_a') - game.wparam(rw.id, 'seg_biz_price') + game.param('seg_biz_freq') * ln(3)
                       + game.param('seg_biz_comfort') * (1 / 6.0) * sqrt(v_block)),
      (m.n_lei * v_sl, game.param('seg_lei_a') - game.wparam(rw.id, 'seg_lei_price') + game.param('seg_lei_freq') * ln(3)
                       + game.param('seg_lei_comfort') * (1 / 6.0) * sqrt(v_block)),
      (m.n_bud * v_su, game.param('seg_bud_a') - game.wparam(rw.id, 'seg_bud_price') + game.param('seg_bud_freq') * ln(3)
                       + game.param('seg_bud_comfort') * (1 / 6.0) * sqrt(v_block))) as x(n, u);
    v_untap := v_untap * v_grow;
    v_e := greatest(0.3, 1 + v_w / 2 * game.rand_normal()); v_ek := v_e;
    s.untapped_lo := round(v_untap * v_e * (1 - v_w)); s.untapped_hi := round(v_untap * v_e * (1 + v_w));
  end if;

  if p_depth = 'full' then
    s.biz_share := round(m.n_biz / (m.n_biz + m.n_lei + m.n_bud), 2);
    s.lei_share := round(m.n_lei / (m.n_biz + m.n_lei + m.n_bud), 2);
    s.bud_share := round(1 - s.biz_share - s.lei_share, 2);
    s.next_qtr := round(game.season_mix(v_day + 91, m.n_biz, m.n_lei, m.n_bud) / game.season_mix(v_day, m.n_biz, m.n_lei, m.n_bud)
                        * power(1 + game.wparam(rw.id, case when m.intl then 'growth_year_intl' else 'growth_year' end), 91 / 364.0), 2);
  end if;

  -- 0041: gems on the market in the next 26 weeks: a quick study notices something, a full one sizes it; either way the
  -- airline now knows of it
  select min(x.week), max(x.week), max(x.m), min(x.m), array_agg(distinct x.id) into v_g1, v_g2, v_gmax, v_gmin, v_gids
    from game.gem_market(rw.id, m.a, m.b, game.week_of(v_day), game.week_of(v_day) + 25) x where abs(x.m - 1) > 0.05;
  if v_gids is not null then
    v_gpk := case when v_gmax - 1 >= 1 - v_gmin then v_gmax else v_gmin end;
    s.gem_note := case when p_depth = 'quick' then 'Something unusual is coming on this market in the next six months.'
      else format('Unusual demand ahead: about %s%s%% at its peak, between weeks %s and %s.', case when v_gpk >= 1 then '+' else '-' end,
                  round(abs(v_gpk - 1) * 100 * greatest(0.3, 1 + game.param('gem_study_width') / 2 * game.rand_normal())), v_g1, v_g2) end;
    update game.world_gems set known_by = array_append(known_by, p_airline) where id = any (v_gids) and not p_airline = any (known_by);
  end if;

  -- 0059: the study is what autopilot now knows of the market: its travellers figure against the truth, and how sure
  if v_ek is not null then
    insert into game.market_knowledge as k (airline_id, a, b, src, err, sd, game_day)
    values (p_airline, m.a, m.b, p_depth, ln(v_ek::float8), (v_w / 2)::float8, v_day)
    on conflict (airline_id, a, b) do update set src = excluded.src, err = excluded.err, sd = excluded.sd, game_day = excluded.game_day
      where excluded.sd <= k.sd;
  end if;
  insert into public.route_studies (airline_id, world_id, a, b, game_day, depth, carriers, flying_lo, flying_hi, turned_lo, turned_hi,
                                    lf_lo, lf_hi, untapped_lo, untapped_hi, biz_share, lei_share, bud_share, next_qtr, gem_note)
  values (s.airline_id, s.world_id, s.a, s.b, s.game_day, s.depth, s.carriers, s.flying_lo, s.flying_hi, s.turned_lo, s.turned_hi,
          s.lf_lo, s.lf_hi, s.untapped_lo, s.untapped_hi, s.biz_share, s.lei_share, s.bud_share, s.next_qtr, s.gem_note)
  returning id into s.id;
  return to_jsonb(s);
end $function$;
