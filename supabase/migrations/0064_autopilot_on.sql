-- 0064: autopilot's learning is switched on (spec 14.52; the owner, 11 Dec 2026: "switch on the autopilot learning
-- please [...] do whatever needs to be done for it").
--
-- 1. THE SWITCH. autopilot_skill 0.84, bot_skill 0.87, ps_market_sd 0.5: the sizes 0057 was measured with. From the next
--    week of selling in every world, autopilot prices from what it has learned of a market, not from the market's own
--    figures: its forecast of travellers starts from a rough guess (or the airline's study, 0059) and every flown week
--    counts for more; its figure for how much a city pair's travellers mind the price starts at the region's; near
--    departure it sees rivals' fares a week late. The computer-run airlines the same, a little ahead. Each city pair
--    now has a price sensitivity of its own. A game admin can still set the skill on the Admin screen (1 = off).
--    Every airline earns less than with an autopilot that knew everything (measured for 0057: players' ticket money
--    about 12% lower). The 200-day fingerprint changes and is recorded again.
--
-- 2. WHAT A QUOTE SELLS TO (public.lever_quote, public.rm_preview). Both sold the weeks ahead to the market's own
--    expected travellers. With learning on, that would have told a player the truth about the market: move the
--    forecast until "as expected" earns most, and the forecast is right. They now sell to the travellers the airline's
--    own autopilot expects, who mind the price as it believes (game.rm_believe): a quote is what the airline's RM team
--    expects, never what the market holds. With learning off the two are the same, and nothing changes.
--
-- 3. PRICE RESEARCH STARTS BY ITSELF, ON EVERY ROUTE, FOR EVERY AIRLINE (ptest_auto 1). The owner dropped the price test's
--    button (9 Dec: no real opposite) and ruled that autopilot is not short of hands (11 Dec: "it can do as much
--    research as required, the pace can be slow but one market cant wait for the other market to finish"). So the
--    engine starts 0063's test on each route as soon as it has ptest_min_flown (4) flown flight weeks, for players on
--    autopilot's fares and for computer-run airlines alike, every route at once; a signed-in player can no longer start
--    one. The test itself is 0063's, unchanged: four weeks of fares 8% above and below, then the city pair is known to
--    within about 10%. (With ptest_auto 0 it is 0063 as built: a player starts it, a computer-run airline one at a time
--    where it pays; the checks written for 0063 run that way.)
--
-- Known, and not changed here: a tested city pair stays known for the season, which the owner's rule that autopilot
-- never finishes learning (principle 12) will change when markets move; a quote still plays the rivals forward with
-- their own plans and beliefs.

update public.game_params set num = 0.84 where key = 'autopilot_skill';
update public.game_params set num = 0.87 where key = 'bot_skill';
update public.game_params set num = 0.5 where key = 'ps_market_sd';
insert into public.game_params (key, num, note) values
('ptest_auto', 1, 'price research: 1 = autopilot starts it by itself on every route with ptest_min_flown flown weeks, for every airline, and players cannot start one (0064); 0 = as 0063: a player starts it, computer-run airlines by bot_ptest_payback');

-- A quote's world is the asking airline's belief: on each of its markets and flight weeks in pg_temp._r2 / _m2, the
-- travellers still to come are the ones its autopilot expects (the market's expected travellers times its own forecast
-- multiple) and they mind the price as it believes. Every airline's forecast multiple is scaled back by the same factor,
-- so each still forecasts what it forecast (the asking airline's becomes 1: in its own picture it is right).
create or replace function game.rm_believe(p_airline uuid) returns void
language plpgsql set search_path to '' as $$
begin
  drop table if exists pg_temp._bl;
  create temp table _bl on commit drop as
  select r.a, r.b, r.week, greatest(1e-6, avg(r.fcm)) as fcm, avg(r.psb) as psb
    from pg_temp._r2 r where r.airline_id = p_airline group by r.a, r.b, r.week;
  update pg_temp._m2 q set tb = q.tb * f.fcm, tl = q.tl * f.fcm, tu = q.tu * f.fcm, psx = f.psb
    from pg_temp._bl f where f.a = q.a and f.b = q.b and f.week = q.week;
  update pg_temp._r2 r set fcm = r.fcm / f.fcm, psx = f.psb
    from pg_temp._bl f where f.a = r.a and f.b = r.b and f.week = r.week;
end $$;

-- public.lever_quote
CREATE OR REPLACE FUNCTION public.lever_quote(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET jit TO 'off'
 SET statement_timeout TO '30s'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_v0 int; v_w0 int; v_w1 int; v_w int; v_k int; v_near int := game.param('rm_near_weeks')::int;
  v_days int := greatest(1, least(7, game.param('rm_preview_days')::int));
  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;
  v_c int; v_f float8; v_km float8;
begin
  rw := game.actor(p_airline, false);
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  if p_pct is null or p_pct = 0 or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;
  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then
    raise exception 'Fares are on the price list: let autopilot move them first'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  select min(x), max(x) into v_w0, v_w1 from unnest(p_weeks) x;
  if v_w0 < v_v0 or v_w1 > v_v0 + game.param('sale_weeks')::int - 1 then raise exception 'That week is not on sale yet'; end if;
  select array_agg(distinct m.a || '-' || m.b) into v_markets
    from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
   where r.airline_id = p_airline and r.status = 'open' and (p_route is null or r.id = p_route);
  if v_markets is null then return '[]'; end if;

  perform game.sell_g(rw.id);
  select * into g from pg_temp._g;
  drop table if exists pg_temp._po;
  create temp table _po (opt int, route_id uuid, week int, seats float8, sold float8, rev float8, spill float8, spoil float8,
                         bumped float8, comp float8) on commit drop;

  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 z where not exists (
      select 1 from pg_temp._r2 y where y.airline_id = p_airline and y.a = z.a and y.b = z.b and y.week = z.week
        and (p_route is null or y.route_id = p_route));
    delete from pg_temp._r2 where not (week = any (p_weeks));
    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- 0064: sold to the travellers the airline's own autopilot expects, who mind the price as it believes
    perform game.rm_believe(p_airline);
    -- The four cases sell side by side in this one run, each on week numbers of its own (case k: the week + 1000 k;
    -- the engine's steps use a flight week only as a key, and its weeks to go from n). Case 0: the forecast left as
    -- it stands, the travellers as autopilot expects. 1: the forecast moved, travellers as expected. 2: left as it
    -- stands, the travellers as the moved forecast says. 3: moved, and they come as it says.
    for v_c in 1..3 loop
      drop table if exists pg_temp._rk;
      drop table if exists pg_temp._mk;
      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;
      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;
      update pg_temp._rk set week = week + 1000 * v_c;
      update pg_temp._mk set week = week + 1000 * v_c;
      insert into pg_temp._r2 select * from pg_temp._rk;
      insert into pg_temp._m2 select * from pg_temp._mk;
    end loop;
    update pg_temp._r2 r set infl = 1 + p_pct / 100.0
     where r.airline_id = p_airline and r.route_id = p_route and r.week / 1000 in (1, 3);
    -- what the market really does in cases 2 and 3: the travellers still to come are scaled, and every airline's
    -- forecast is scaled back, so each believes what it believed (the airline's own moved forecast is then right)
    v_f := 1 + p_pct / 100.0;
    update pg_temp._m2 set tb = tb * v_f, tl = tl * v_f, tu = tu * v_f where week / 1000 in (2, 3);
    update pg_temp._r2 set infl = infl / v_f where week / 1000 in (2, 3);
    update pg_temp._r2 set cap_e = se * (1 + ob * nse), cap_b = sb * (1 + ob * nsb);
    update pg_temp._r2 set re = greatest(0, cap_e - s_e), rb = greatest(0, cap_b - s_b);

    -- sell each week until the flight weeks fly
    for v_w in v_v0..v_w1 loop
      update pg_temp._r2 set n = week % 1000 - v_w;
      update pg_temp._m2 set n = week % 1000 - v_w;
      perform game.rm_arrivals(false);
      perform game.rm_bands();
      v_k := case when exists (select 1 from pg_temp._r2 where n < v_near) then v_days else 1 end;
      update pg_temp._r2 set dw = 7.0 / v_k;
      for d in 0..v_k - 1 loop
        update pg_temp._r2 set sopen = (week % 1000 - 1) * 7 + 1 - ((v_w - 1) * 7 + 1 + d * 7 / v_k) >= saver_days;
        perform game.rm_attract();
        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine
        perform game.rm_attract();
        perform game.rm_book();
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp)
      select r.week / 1000, r.route_id, r.week % 1000, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb)
        from pg_temp._r2 r
        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week % 1000
        cross join lateral (select r.s_e + r.g_bs + r.g_bf + r.g_ls + r.g_lf + r.g_us + r.g_uf + r.g_cxb + r.g_cxl + r.g_cxu as sold_e,
                                   r.s_b + r.g_bb as sold_b,
                                   x.rev_e + r.rev_e * r.fxm as rev_e, x.rev_b + r.rev_b * r.fxm as rev_b) f0
        cross join lateral (select f0.*, f0.sold_e * r.nse as ns_e, f0.sold_b * r.nsb as ns_b,
                                   coalesce(f0.rev_e / nullif(f0.sold_e, 0), 0) as fe, coalesce(f0.rev_b / nullif(f0.sold_b, 0), 0) as fb) f
        -- those who cannot board: E[max(0, sold - no-shows - seats)], no-shows swinging week to week as the engine's
        cross join lateral (select game.rm_excess(f.sold_e - f.ns_e - r.se, greatest(0.5, g.noshow_week_sd * f.ns_e)) as be,
                                   game.rm_excess(f.sold_b - f.ns_b - r.sb, greatest(0.5, g.noshow_week_sd * f.ns_b)) as bb) z
       where r.airline_id = p_airline and r.week % 1000 = v_w and (p_route is null or r.route_id = p_route);
      delete from pg_temp._r2 where week % 1000 <= v_w;
      delete from pg_temp._m2 where week % 1000 <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    exit;
  end loop;

  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;
  select jsonb_build_object(
      'weeks', (select jsonb_agg(x order by x) from (select distinct x from unnest(p_weeks) x) y), 'pct', p_pct,
      'seats', round(max(p.seats) filter (where p.opt = 0)), 'ask', round(2 * max(p.seats) filter (where p.opt = 0) * v_km),
      'as_expected', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 0)), 'set', round(max(p.net) filter (where p.opt = 1))),
      'as_set', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 2)), 'set', round(max(p.net) filter (where p.opt = 3))))
    into v_res
    from (select opt, sum(seats)::numeric as seats, (2 * sum(rev - comp))::numeric as net from pg_temp._po group by opt) p;
  return v_res;
end $function$;

-- public.rm_preview
CREATE OR REPLACE FUNCTION public.rm_preview(p_airline uuid, p_route uuid, p_week integer, p_options jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET jit TO 'off'
 SET statement_timeout TO '30s'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_v0 int; v_w0 int; v_w1 int; v_w int; v_k int; v_near int := game.param('rm_near_weeks')::int;
  v_days int := greatest(1, least(7, game.param('rm_preview_days')::int));
  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;
begin
  rw := game.actor(p_airline, false);
  if jsonb_typeof(p_options) <> 'array' or jsonb_array_length(p_options) not between 1 and 5 then raise exception 'Compare one to five choices'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  if p_week is not null then
    if p_route is null then raise exception 'Choose the route'; end if;
    v_w0 := p_week; v_w1 := p_week;
  elsif p_route is not null then v_w0 := v_v0; v_w1 := v_v0 + 7;
  else v_w0 := v_v0; v_w1 := v_v0 + 3; end if;
  if v_w0 < v_v0 or v_w1 > v_v0 + game.param('sale_weeks')::int - 1 then raise exception 'That week is not on sale yet'; end if;
  for o in select value from jsonb_array_elements(p_options) loop
    if jsonb_typeof(o) <> 'object' then raise exception 'Each choice is a set of levers'; end if;
    if o ->> 'policy' is not null and not exists (select 1 from public.rm_strategies where key = o ->> 'policy') then
      raise exception 'Choose Fill every seat, Balanced, Top fares or Follow the market'; end if;
    if o ->> 'overbook' is not null and o ->> 'overbook' not in ('off', 'careful', 'standard', 'aggressive') then
      raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
    if o ->> 'saver_days' is not null and (o ->> 'saver_days')::int not in (3, 7, 14, 21) then
      raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;
    if o ->> 'demand_pct' is not null and (o ->> 'demand_pct')::int not between -50 and 100 then
      raise exception 'Demand can be set from -50%% to +100%%'; end if;
  end loop;
  select array_agg(distinct m.a || '-' || m.b) into v_markets
    from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
   where r.airline_id = p_airline and r.status = 'open' and (p_route is null or r.id = p_route);
  if v_markets is null then return '[]'; end if;

  perform game.sell_g(rw.id);
  select * into g from pg_temp._g;
  drop table if exists pg_temp._po;
  create temp table _po (opt int, route_id uuid, week int, seats float8, sold float8, rev float8, spill float8, spoil float8,
                         bumped float8, comp float8) on commit drop;

  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  for o in select value from jsonb_array_elements(p_options) loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 z where not exists (
      select 1 from pg_temp._r2 y where y.airline_id = p_airline and y.a = z.a and y.b = z.b and y.week = z.week
        and (p_route is null or y.route_id = p_route));
    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- 0064: sold to the travellers the airline's own autopilot expects, who mind the price as it believes
    perform game.rm_believe(p_airline);
    -- this choice's levers on the airline's flight weeks in scope
    update pg_temp._r2 r set
      policy = coalesce(o ->> 'policy', r.policy),
      bpm = coalesce(s.bp_mult, r.bpm), mkm = coalesce(s.markup_mult, r.mkm), lo = coalesce(s.lo2, r.lo), hi = coalesce(s.hi2, r.hi), gap = coalesce(s.follow_gap, r.gap),
      ob = case when o ->> 'overbook' is not null then game.param('rm_ob_' || (o ->> 'overbook'))::float8 else r.ob end,
      saver_days = coalesce((o ->> 'saver_days')::int, r.saver_days),
      fmin = case when o ? 'fare_min' then (o ->> 'fare_min')::float8 else r.fmin end,
      fmax = case when o ? 'fare_max' then (o ->> 'fare_max')::float8 else r.fmax end,
      infl = case when o ? 'demand_pct' then 1 + coalesce((o ->> 'demand_pct')::float8, 0) / 100 else r.infl end
      from (select 1) one left join public.rm_strategies s on s.key = o ->> 'policy'
     where r.airline_id = p_airline and (p_route is null or r.route_id = p_route);
    update pg_temp._r2 set cap_e = se * (1 + ob * nse), cap_b = sb * (1 + ob * nsb);
    update pg_temp._r2 set re = greatest(0, cap_e - s_e), rb = greatest(0, cap_b - s_b);

    -- sell each week until the flight weeks fly
    for v_w in v_v0..v_w1 loop
      update pg_temp._r2 set n = week - v_w;
      update pg_temp._m2 set n = week - v_w;
      perform game.rm_arrivals(false);
      perform game.rm_bands();
      v_k := case when exists (select 1 from pg_temp._r2 where n < v_near) then v_days else 1 end;
      update pg_temp._r2 set dw = 7.0 / v_k;
      for d in 0..v_k - 1 loop
        update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - ((v_w - 1) * 7 + 1 + d * 7 / v_k) >= saver_days;
        perform game.rm_attract();
        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine
        perform game.rm_attract();
        perform game.rm_book();
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp)
      select v_i, r.route_id, r.week, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb)
        from pg_temp._r2 r
        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week
        cross join lateral (select r.s_e + r.g_bs + r.g_bf + r.g_ls + r.g_lf + r.g_us + r.g_uf + r.g_cxb + r.g_cxl + r.g_cxu as sold_e,
                                   r.s_b + r.g_bb as sold_b,
                                   x.rev_e + r.rev_e * r.fxm as rev_e, x.rev_b + r.rev_b * r.fxm as rev_b) f0
        cross join lateral (select f0.*, f0.sold_e * r.nse as ns_e, f0.sold_b * r.nsb as ns_b,
                                   coalesce(f0.rev_e / nullif(f0.sold_e, 0), 0) as fe, coalesce(f0.rev_b / nullif(f0.sold_b, 0), 0) as fb) f
        -- those who cannot board: E[max(0, sold - no-shows - seats)], no-shows swinging week to week as the engine's
        cross join lateral (select game.rm_excess(f.sold_e - f.ns_e - r.se, greatest(0.5, g.noshow_week_sd * f.ns_e)) as be,
                                   game.rm_excess(f.sold_b - f.ns_b - r.sb, greatest(0.5, g.noshow_week_sd * f.ns_b)) as bb) z
       where r.airline_id = p_airline and r.week = v_w and (p_route is null or r.route_id = p_route);
      delete from pg_temp._r2 where week <= v_w;
      delete from pg_temp._m2 where week <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    v_i := v_i + 1;
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('option', p.opt, 'levers', p_options -> p.opt,
           'seats', round(p.seats), 'sold', round(p.sold), 'load', round((p.sold - p.bumped) / nullif(p.seats, 0), 3),
           'avg_fare', round(p.rev / nullif(p.sold - p.bumped, 0)), 'spill', round(p.spill), 'spoil', round(p.spoil),
           'bumped', round(p.bumped, 1),
           'revenue', round(2 * p.rev), 'compensation', round(2 * p.comp), 'net', round(2 * (p.rev - p.comp))) order by p.opt), '[]')
    into v_res
    from (select opt, sum(seats)::numeric as seats, sum(sold)::numeric as sold, sum(rev)::numeric as rev, sum(spill)::numeric as spill,
                 sum(spoil)::numeric as spoil, sum(bumped)::numeric as bumped, sum(comp)::numeric as comp from pg_temp._po group by opt) p;
  return jsonb_build_object('weeks', jsonb_build_array(v_w0, v_w1), 'options', v_res);
end $function$;

-- game.ptest_week
CREATE OR REPLACE FUNCTION game.ptest_week(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_w int := game.week_of(p_day); j jsonb; v_zb float8; v_pay float8; r record;
  v_auto boolean := coalesce(game.param('ptest_auto'), 0) > 0;   -- 0064
begin
  delete from public.price_tests t
   where t.world_id = p_world and t.end_week > v_w
     and (exists (select 1 from public.routes x where x.id = t.route_id and x.status <> 'open')
          or exists (select 1 from public.airline_rm n join public.airlines al on al.id = n.airline_id
                      where n.airline_id = t.airline_id and n.pricing = 'list' and not al.is_ai));
  -- 0064: autopilot starts its own price research on every route that can have it, for every airline, all at once
  -- (ptest_routes gives 'open' only where learning is on, fares are autopilot's and the route has flown long enough)
  if v_auto then
    for r in
      select al.id as airline_id, q.route_id
        from public.airlines al
        cross join lateral game.ptest_routes(al.id) q
       where al.world_id = p_world and al.status = 'active' and q.state = 'open'
       order by al.id, q.route_id
    loop
      begin
        perform public.start_price_test(r.airline_id, r.route_id);
      exception when others then   -- research that cannot start must never stop the world's day (as 0044)
        raise warning 'price research not started for airline % on route %: %', r.airline_id, r.route_id, sqlerrm;
      end;
    end loop;
    return;
  end if;
  v_pay := coalesce(game.param('bot_ptest_payback'), 0)::float8;
  if v_pay <= 0 then return; end if;
  j := game.params_for(p_world);
  v_zb := game.ap_z(coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8), (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8);
  if v_zb <= 0 then return; end if;   -- they know every market already
  for r in
    select distinct on (al.id) al.id as airline_id, q.route_id
      from public.airlines al
      cross join lateral game.ptest_routes(al.id) q
     where al.world_id = p_world and al.is_ai and al.status = 'active'
       and q.state = 'open' and q.lost / greatest(1, q.weeks) * v_pay > q.cost
       and not exists (select 1 from public.price_tests t where t.airline_id = al.id and t.end_week > v_w)   -- one at a time
     order by al.id, q.lost desc, q.route_id
  loop
    begin
      perform public.start_price_test(r.airline_id, r.route_id);
    exception when others then   -- a test that cannot start must never stop the world's day (as 0044)
      raise warning 'price test not started for airline % on route %: %', r.airline_id, r.route_id, sqlerrm;
    end;
  end loop;
end $function$;

-- public.start_price_test
CREATE OR REPLACE FUNCTION public.start_price_test(p_airline uuid, p_route uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype; q record; v_nxt int; v_n int := game.param('ptest_weeks')::int;
begin
  rw := game.actor(p_airline, false);
  -- 0064: autopilot starts its own research; the engine calls this for every airline, a signed-in player cannot
  if coalesce(game.param('ptest_auto'), 0) > 0 and not game.is_server() then
    raise exception 'Autopilot starts its price research by itself'; end if;
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_route is null then raise exception 'Choose the route'; end if;
  select * into q from game.ptest_routes(p_airline) x where x.route_id = p_route;
  if not found then raise exception 'Not your route'; end if;
  if q.state = 'closed' then raise exception 'That route is not open';
  elsif q.state = 'running' then raise exception 'A price test is already running on this route';
  elsif q.state in ('known', 'knows') then raise exception 'Autopilot already knows what this market pays';
  elsif q.state = 'list' then raise exception 'Fares are on the price list: let autopilot move them first';
  elsif q.state = 'early' then raise exception 'Fly this route for % weeks first', game.param('ptest_min_flown')::int;
  end if;
  v_nxt := (rw.game_day + 6) / 7 + 1;
  insert into public.price_tests (world_id, airline_id, route_id, a, b, start_week, end_week, cost_est, lost_week)
  values (rw.id, p_airline, p_route, q.a, q.b, v_nxt, v_nxt + v_n, round(q.cost), round(q.lost / greatest(1, q.weeks)));
  return jsonb_build_object('start_week', v_nxt, 'end_week', v_nxt + v_n, 'cost', round(q.cost::numeric));
end $function$;

revoke all on function game.rm_believe(uuid) from public, anon, authenticated;
