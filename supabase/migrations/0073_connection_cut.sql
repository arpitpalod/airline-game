-- Migration 0073 (spec 14.61; the owner, 13 Dec 2026, 01:33 IST): A CONNECTION'S CUT IS WORKED OUT ON THE GO.
--
-- His words: "can we not fixate this at 10, 20, 30 and make it variable calculated on the go. Let's also keep it
-- anything between 0 and 50%"; "can we atleast make it weighted average by distance"; "Until 50% cheaper on one market
-- in connection is fine as long as it's not selling"; the way round "as global setting that can be changed. Keep it
-- 1.7 by default".
--
-- ONE RULE CHANGES (the fingerprint is new and recorded). Since 0071 a connection sold at the average of its two
-- routes' settings (90, 80 or 70%) of the city pair's own fare, shared between the routes by their own fares. Now:
--   * the city pair's own fare (0071: its cheapest nonstop on sale with seats left, or its reference fare at the
--     world's fare level) is split between the connection's two flights BY DISTANCE;
--   * each flight takes its own cut off its part: conn_cut_rate (G, 1) times the share of its seats autopilot expects
--     to fly empty at its lowest sensible fare (seats left less the travellers it still expects, over its seats), at
--     most conn_cut_max (G, 0.5). A flight expected to fill gives nothing off; one expected to fly 30% empty gives 30%
--     off its part; one expected to fly half empty or worse gives half off;
--   * so the ticket's cut is the average of the two flights' cuts weighted by distance, and it is worked out again
--     every week of selling from what autopilot then believes;
--   * as before, a flight takes the traveller only while its part covers its bid price and its seats for connecting
--     travellers last.
-- route_plans.conn_pct is no longer read by this engine (the first engine, which only the older checks run, still
-- reads it); a route's setting (public.conn_options) now says only how many of its seats connecting travellers may
-- take. The way round stays conn_calc_detour (1.7 since 0071): the Admin screen gets a Connections card for it and for
-- the two new values. Nothing is hard coded: both sizes are game values.
--
-- Also: game.action_text keeps a number's decimals in a register text ({n:key} wrote 1.7 as 2; every value named so
-- far was whole). And game.truth_connections (the data bank) gives the new rule and, for each airport a pair could go through, the
-- fare with no cut and with the deepest, and the share of the pair's travellers each would win.

insert into public.game_params (key, num, note) values
  ('conn_cut_max', 0.5, 'the deepest cut a flight gives connecting travellers on its part of the city pair''s fare (0073)'),
  ('conn_cut_rate', 1, 'a flight''s cut for connecting travellers per share of its seats autopilot expects to fly empty: at 1, a flight expected to fly 30% empty gives 30% off its part (0073)');
update public.game_params set note = note || '; not read by the second engine since 0073 (a connection''s price is worked out on the go)' where key in ('conn_pct_min', 'conn_pct_max');

update public.conn_options set line = 'Connecting travellers may take 1 seat in 10' where key = 'locals';
update public.conn_options set line = 'Connecting travellers may take 3 seats in 10' where key = 'balanced';
update public.conn_options set line = 'Connecting travellers may take 6 seats in 10' where key = 'feed';

-- game.rm_sell
CREATE OR REPLACE FUNCTION game.rm_sell(p_world uuid, p_day integer)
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
  v_cmax float8 := greatest(0, least(1, game.param('conn_cut_max')))::float8;
  v_crate float8 := greatest(0, game.param('conn_cut_rate'))::float8;
  t int;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  perform game.ptest_week(p_world, p_day);   -- 0063: price tests that cannot finish are dropped; computer-run airlines start theirs
  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route
  perform game.rm_setup(p_world, p_day);
  perform game.rm_arrivals(true);
  perform game.rm_bands();

  -- connections (as the first engine's network selling): each a pair of the airline's routes through one airport
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far, s.rp / s.ref as fi
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         m.ref_fare::float8 * l1.fi as pfare, l1.hub,   -- 0071: the pair's own fare (its reference fare at the world's fare level until a nonstop is found below)
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;

  -- ---------- seven days of selling ----------
  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections sell the whole week's on this day, at their routes' fares and bid prices then
  update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - p_day >= saver_days;
  perform game.rm_attract();
  perform game.rm_price(0, true);
  -- 0071: the pair's own fare is the cheapest fare on sale today among its nonstops with seats left, whoever flies them
  update pg_temp._cn2 c set pfare = n.fare
    from (select a, b, week, min(case when sopen then ps else pf end) as fare from pg_temp._r2
           where cap_e - s_e > 0.5 group by a, b, week) n
   where n.a = c.a and n.b = c.b and n.week = c.week;
  -- 0073: the pair's fare is split between the two flights by distance, and each takes its own cut off its part: the
  -- share of its seats autopilot expects to fly empty at its lowest sensible fare (conn_cut_rate of it, at most conn_cut_max)
  drop table if exists pg_temp._ccut;
  create temp table _ccut on commit drop as
  select r.route_id, r.week, r.km, r.bpe, r.cap_e, r.s_e, r.s_cx, r.cshare,
         least(v_cmax, v_crate * greatest(0, r.re - coalesce(z.ce, 0)) / greatest(r.cap_e, 1)) as cut
    from pg_temp._r2 r
    left join (select route_id, week, sum(ce) as ce from pg_temp._b2 group by route_id, week) z on z.route_id = r.route_id and z.week = r.week
   where r.nw;
  create index on pg_temp._ccut (route_id, week);
  update pg_temp._cn2 c set p1 = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut), p2 = c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut),
         open_ = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut) >= r1.bpe and c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut) >= r2.bpe
           and least(r1.cap_e - r1.s_e, r1.cshare * r1.cap_e - r1.s_cx) > 0.5
           and least(r2.cap_e - r2.s_e, r2.cshare * r2.cap_e - r2.s_cx) > 0.5
    from pg_temp._ccut r1, pg_temp._ccut r2
   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;
  update pg_temp._cn2 c set
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  perform game.rm_attract();
  perform game.rm_oracle(0);   -- 0056: what each seat worth would bring this step (reads only)
  perform game.rm_connect();
  -- 0072: what each connection sold this week, kept for the data bank (read by nothing in the engine)
  insert into public.connection_weeks (world_id, airline_id, a, b, hub, week, r1, r2, bk_b, bk_l, bk_u, rev1, rev2)
  select p_world, c.airline_id, c.a, c.b, c.hub, c.week, c.r1, c.r2, c.db * c.f, c.dl * c.f, c.du * c.f,
         (c.db + c.dl + c.du) * c.f * c.p1, (c.db + c.dl + c.du) * c.f * c.p2
    from pg_temp._cn2 c where c.f > 0 and c.db + c.dl + c.du > 0
  on conflict (world_id, airline_id, a, b, hub, week) do update
    set bk_b = public.connection_weeks.bk_b + excluded.bk_b, bk_l = public.connection_weeks.bk_l + excluded.bk_l,
        bk_u = public.connection_weeks.bk_u + excluded.bk_u, rev1 = public.connection_weeks.rev1 + excluded.rev1,
        rev2 = public.connection_weeks.rev2 + excluded.rev2, r1 = excluded.r1, r2 = excluded.r2;
  perform game.rm_book();

  -- far flight weeks are done for the week: set them aside
  drop table if exists pg_temp._r2f;
  create temp table _r2f on commit drop as select * from pg_temp._r2 where dw > 1;
  delete from pg_temp._r2 where dw > 1;
  drop table if exists pg_temp._b2f;
  create temp table _b2f on commit drop as select b.* from pg_temp._b2 b join pg_temp._r2f f on f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._b2 b using pg_temp._r2f f where f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
  update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0;   -- connections sold on day one

  -- days two to seven: near flight weeks only, priced each morning
  for t in 1..6 loop
    update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - (p_day + t) >= saver_days;
    perform game.rm_attract();
    perform game.rm_price(t, false);
    perform game.rm_attract();
    perform game.rm_oracle(t);   -- 0056
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
end $function$;

-- public.connection_quote
CREATE OR REPLACE FUNCTION public.connection_quote(p_airline uuid, p_route uuid)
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
  v_c int; v_km float8; v_now text; v_keys text[]; v_me text;
  v_cmax float8 := greatest(0, least(1, game.param('conn_cut_max')))::float8;
  v_crate float8 := greatest(0, game.param('conn_cut_rate'))::float8;
begin
  rw := game.actor(p_airline, false);
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  v_w0 := v_v0; v_w1 := v_v0 + 3;   -- the next four flight weeks, sold until they fly

  perform game.sell_g(rw.id);
  select * into g from pg_temp._g;
  -- In the run: the route's own market, its partners' (the airline's other open routes through either of its ends that
  -- sell connections, where the two legs make a connection by the engine's rule) and the markets between their far ends.
  select least(r.origin, r.dest) || '-' || greatest(r.origin, r.dest) into v_me from public.routes r where r.id = p_route;
  with me as (select r.id, r.origin, r.dest, m.km::float8 as km from public.routes r
                join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route),
  pr as (
    select case when me.origin = h.hub then me.dest else me.origin end as far0,
           case when o.origin = h.hub then o.dest else o.origin end as far1, me.km as km0, mo.km::float8 as km1,
           least(o.origin, o.dest) || '-' || greatest(o.origin, o.dest) as mkt
      from me cross join lateral (values (me.origin), (me.dest)) h(hub)
      join public.routes o on o.airline_id = p_airline and o.status = 'open' and o.id <> me.id and h.hub in (o.origin, o.dest)
      join public.route_plans op on op.route_id = o.id and op.network
      join public.markets mo on mo.a = least(o.origin, o.dest) and mo.b = greatest(o.origin, o.dest)
     where me.km >= g.conn_min_leg_km and mo.km >= g.conn_min_leg_km),
  od as (
    select pr.mkt, m.a || '-' || m.b as odm
      from pr join public.markets m on m.a = least(pr.far0, pr.far1) and m.b = greatest(pr.far0, pr.far1)
     where pr.far0 <> pr.far1 and pr.km0 + pr.km1 <= g.conn_calc_detour * m.km)
  select array_agg(distinct y.x) into v_markets from (select od.mkt as x from od union select od.odm from od) y;
  if v_markets is null then   -- no connection can be made over this route: nothing to choose
    return jsonb_build_object('none', true,
      'others', (select count(*) from public.routes o join public.routes me on me.id = p_route
                  where o.airline_id = p_airline and o.status = 'open' and o.id <> me.id
                    and (me.origin in (o.origin, o.dest) or me.dest in (o.origin, o.dest))));
  end if;
  v_markets := v_markets || v_me;
  drop table if exists pg_temp._po;
  create temp table _po (opt int, route_id uuid, week int, seats float8, sold float8, rev float8, spill float8, spoil float8,
                         bumped float8, comp float8, cx float8) on commit drop;

  -- 0070: the city pairs this route would reach by connection only are markets too, whatever its setting now
  perform set_config('game.conn_as_if', p_route::text, true);
  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 where week < v_w0 or week > v_w1;
    -- nothing of the route flies in those four weeks (before its first flights): nothing to quote yet
    if not exists (select 1 from pg_temp._r2 where route_id = p_route) then
      return jsonb_build_object('none', true, 'wait', true); end if;
    delete from pg_temp._m2 q where not q.conly   -- 0070: a city pair reached by connection only stays
       and not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- 0064: sold to the travellers the airline's own autopilot expects, who mind the price as it believes
    perform game.rm_believe(p_airline);
    -- connections sold in the weeks ahead count against a route's share of seats for them (the engine reads them
    -- again each week; here they are added to what was sold before the run)
    alter table pg_temp._r2 add column cx0 float8;
    update pg_temp._r2 set cx0 = s_cx;
    -- One case a setting (public.conn_options, in its order), side by side in this one run, each on week numbers of
    -- its own (case k: the week + 1000 k; the engine's steps use a flight week only as a key, and its weeks to go
    -- from n). Only this route's setting differs between the cases.
    select array_agg(o.key order by o.sort) into v_keys from public.conn_options o;
    for v_c in 1..array_length(v_keys, 1) - 1 loop
      drop table if exists pg_temp._rk;
      drop table if exists pg_temp._mk;
      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;
      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;
      update pg_temp._rk set week = week + 1000 * v_c;
      update pg_temp._mk set week = week + 1000 * v_c;
      insert into pg_temp._r2 select * from pg_temp._rk;
      insert into pg_temp._m2 select * from pg_temp._mk;
    end loop;
    update pg_temp._r2 r set nw = o.network, cpct = coalesce(o.conn_pct, r.cpct)::float8, cshare = coalesce(o.conn_share, r.cshare)::float8
      from (select c.network, c.conn_pct, c.conn_share, row_number() over (order by c.sort) - 1 as k from public.conn_options c) o
     where r.route_id = p_route and r.week / 1000 = o.k;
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
        if d = 0 then   -- connections sell the whole week's travellers on its first day, as game.rm_sell
          update pg_temp._r2 set s_cx = cx0 + g_cxb + g_cxl + g_cxu;
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far, s.rp / s.ref as fi
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         m.ref_fare::float8 * l1.fi as pfare, l1.hub,   -- 0071: the pair's own fare (its reference fare at the world's fare level until a nonstop is found below)
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;
  -- 0071: the pair's own fare is the cheapest fare on sale today among its nonstops with seats left, whoever flies them
  update pg_temp._cn2 c set pfare = n.fare
    from (select a, b, week, min(case when sopen then ps else pf end) as fare from pg_temp._r2
           where cap_e - s_e > 0.5 group by a, b, week) n
   where n.a = c.a and n.b = c.b and n.week = c.week;
  -- 0073: the pair's fare is split between the two flights by distance, and each takes its own cut off its part: the
  -- share of its seats autopilot expects to fly empty at its lowest sensible fare (conn_cut_rate of it, at most conn_cut_max)
  drop table if exists pg_temp._ccut;
  create temp table _ccut on commit drop as
  select r.route_id, r.week, r.km, r.bpe, r.cap_e, r.s_e, r.s_cx, r.cshare,
         least(v_cmax, v_crate * greatest(0, r.re - coalesce(z.ce, 0)) / greatest(r.cap_e, 1)) as cut
    from pg_temp._r2 r
    left join (select route_id, week, sum(ce) as ce from pg_temp._b2 group by route_id, week) z on z.route_id = r.route_id and z.week = r.week
   where r.nw;
  create index on pg_temp._ccut (route_id, week);
  update pg_temp._cn2 c set p1 = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut), p2 = c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut),
         open_ = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut) >= r1.bpe and c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut) >= r2.bpe
           and least(r1.cap_e - r1.s_e, r1.cshare * r1.cap_e - r1.s_cx) > 0.5
           and least(r2.cap_e - r2.s_e, r2.cshare * r2.cap_e - r2.s_cx) > 0.5
    from pg_temp._ccut r1, pg_temp._ccut r2
   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;
  update pg_temp._cn2 c set
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
        end if;
        perform game.rm_attract();
        if d = 0 then perform game.rm_connect(); end if;
        perform game.rm_book();
        if d = 0 then update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0; end if;
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp, cx)
      select r.week / 1000, r.route_id, r.week % 1000, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb),
             coalesce(x.bk_cx, 0) + r.g_cxb + r.g_cxl + r.g_cxu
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
       where r.airline_id = p_airline and r.week % 1000 = v_w;
      delete from pg_temp._r2 where week % 1000 <= v_w;
      delete from pg_temp._m2 where week % 1000 <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    exit;
  end loop;

  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;
  -- the setting the route has now, where it is one of the named ones
  select o.key into v_now from public.conn_options o join public.route_plans p on p.route_id = p_route
   where o.network = p.network and (not o.network or (o.conn_pct = p.conn_pct and o.conn_share = p.conn_share)) order by o.sort limit 1;
  return jsonb_build_object(
    'weeks', jsonb_build_array(v_w0, v_w1), 'now', v_now,
    'ask', (select round((2 * sum(p.seats) * v_km)::numeric) from pg_temp._po p where p.opt = 0 and p.route_id = p_route),
    'options', (select jsonb_agg(jsonb_build_object('key', v_keys[q.opt + 1], 'route', round(q.route), 'others', round(q.others),
                   'total', round(q.route) + round(q.others), 'connecting', round(q.cx), 'turned_away', round(q.spill)) order by q.opt)
                  from (select p.opt, coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id = p_route))::numeric, 0) as route,
                               coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id <> p_route))::numeric, 0) as others,
                               coalesce((2 * sum(p.cx) filter (where p.route_id = p_route))::numeric, 0) as cx,
                               coalesce((2 * sum(p.spill) filter (where p.route_id = p_route))::numeric, 0) as spill
                          from pg_temp._po p group by p.opt) q));
end $function$;

-- game.truth_connections
CREATE OR REPLACE FUNCTION game.truth_connections(p_world uuid, p_a text, p_b text, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds; m public.markets; v jsonb;
  v_a text := least(upper(p_a), upper(p_b)); v_b text := greatest(upper(p_a), upper(p_b));
  v_det float8; v_leg float8; v_lam float8; v_fi float8; v_psx float8; v_ns float8; v_pf float8; v_now int; v_ratio float8; v_ratio2 float8; v_cmax float8;
begin
  select * into rw from public.worlds where id = p_world;
  select * into m from public.markets where a = v_a and b = v_b;
  if rw.id is null or m.a is null then return null; end if;
  v := game.params_for(p_world);
  v_det := (v->>'conn_calc_detour')::float8; v_leg := (v->>'conn_min_leg_km')::float8; v_lam := (v->>'nest_lambda')::float8;
  v_now := game.week_of(rw.game_day + 1);
  v_fi := coalesce((select ww.fare_index from public.world_weeks ww where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;
  v_psx := game.market_psx(p_world, v_a, v_b, (v->>'ps_market_sd')::float8);
  -- the pair's own fare for that flight week: the cheapest nonstop Saver fare on sale there, else its reference fare at the world's fare level
  select min(x.price_e) into v_ns from public.route_weeks x join public.routes r on r.id = x.route_id
   where r.world_id = p_world and r.status = 'open' and least(r.origin, r.dest) = v_a and greatest(r.origin, r.dest) = v_b
     and x.week = p_week and x.flown_e is null;
  v_pf := coalesce(v_ns, m.ref_fare * v_fi);
  v_cmax := greatest(0, least(1, (v->>'conn_cut_max')::float8));
  v_ratio := v_pf / m.ref_fare;   -- 0073: with no cut, against the reference fare travellers judge by
  v_ratio2 := (1 - v_cmax) * v_pf / m.ref_fare;   -- and with the deepest cut on both flights
  return jsonb_build_object(
    'rule', jsonb_build_object('times_direct_at_most', v_det, 'each_flight_at_least_km', v_leg,
      'cut_at_most', v_cmax, 'cut_per_empty_share', (v->>'conn_cut_rate')::float8,
      'pair_fare', round(v_pf), 'cheapest_nonstop', round(v_ns), 'reference_fare', round(m.ref_fare * v_fi)),
    -- sold for this flight week, and over the last four flown weeks (both ways)
    'sold', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'name', q.name, 'change_at', q.hub,
                'week', round((2 * q.wk)::numeric, 1), 'week_fare', round(q.wk_fare), 'last4', round((2 * q.l4)::numeric, 1), 'last4_money', round(2 * q.l4m))
                order by q.l4 + coalesce(q.wk, 0) desc, q.code, q.hub)
        from (select al.code, al.name, c.hub,
                     sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week = p_week) as wk,
                     sum(c.rev1 + c.rev2) filter (where c.week = p_week) / nullif(sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week = p_week), 0) as wk_fare,
                     coalesce(sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week between v_now - 4 and v_now - 1), 0) as l4,
                     coalesce(sum(c.rev1 + c.rev2) filter (where c.week between v_now - 4 and v_now - 1), 0) as l4m
                from public.connection_weeks c join public.airlines al on al.id = c.airline_id
               where c.world_id = p_world and c.a = v_a and c.b = v_b and (c.week = p_week or c.week between v_now - 4 and v_now - 1)
               group by al.code, al.name, c.hub) q), '[]'::jsonb),
    -- every airline with two open routes that join the pair within the limit, and whether both sell connections
    'offered', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'name', q.name, 'change_at', q.hub, 'both_sell', q.both,
                'times_direct', round(q.det::numeric, 2)) order by q.both desc, q.det, q.code)
        from (select al.code, al.name, l1.hub, p1.network and p2.network as both, (l1.km + l2.km)::float8 / m.km as det
                from (select r.id, r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, mm.km
                        from public.routes r join public.markets mm on mm.a = least(r.origin, r.dest) and mm.b = greatest(r.origin, r.dest)
                        cross join lateral (values (r.origin), (r.dest)) h(hub)
                       where r.world_id = p_world and r.status = 'open' and mm.km >= v_leg) l1
                join (select r.id, r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, mm.km
                        from public.routes r join public.markets mm on mm.a = least(r.origin, r.dest) and mm.b = greatest(r.origin, r.dest)
                        cross join lateral (values (r.origin), (r.dest)) h(hub)
                       where r.world_id = p_world and r.status = 'open' and mm.km >= v_leg) l2
                  on l2.airline_id = l1.airline_id and l2.hub = l1.hub and l1.far = v_a and l2.far = v_b
                join public.route_plans p1 on p1.route_id = l1.id join public.route_plans p2 on p2.route_id = l2.id
                join public.airlines al on al.id = l1.airline_id
               where l1.km + l2.km <= v_det * m.km) q), '[]'::jsonb),
    -- every airport the pair could be joined through, busiest airport first: what a connection would cost there with
    -- no cut and with the deepest (0073), and the share of the pair's travellers each would win as the only way to fly
    'through', (select jsonb_build_object('airports', count(*), 'largest', coalesce(jsonb_agg(jsonb_build_object(
                'change_at', q.hub, 'city', q.city, 'km', q.k1 + q.k2, 'times_direct', round(q.det::numeric, 2), 'fare', round(v_pf), 'fare_deepest', round((1 - v_cmax) * v_pf),
                'wins_pct', round((100 * (m.n_biz * q.sb + m.n_lei * q.sl + m.n_bud * q.su) / nullif(m.n_biz + m.n_lei + m.n_bud, 0))::numeric, 1),
                'wins_pct_deepest', round((100 * (m.n_biz * q.sb2 + m.n_lei * q.sl2 + m.n_bud * q.su2) / nullif(m.n_biz + m.n_lei + m.n_bud, 0))::numeric, 1))
                order by q.rn) filter (where q.rn <= 12), '[]'::jsonb))
        from (select z.*, ap.city, row_number() over (order by ap.pax_m desc nulls last, z.det, z.hub) as rn,
                     power(z.xb, v_lam) / (1 + power(z.xb, v_lam)) as sb, power(z.xl, v_lam) / (1 + power(z.xl, v_lam)) as sl,
                     power(z.xu, v_lam) / (1 + power(z.xu, v_lam)) as su,
                     power(z.xb2, v_lam) / (1 + power(z.xb2, v_lam)) as sb2, power(z.xl2, v_lam) / (1 + power(z.xl2, v_lam)) as sl2,
                     power(z.xu2, v_lam) / (1 + power(z.xu2, v_lam)) as su2
                from (select h.hub, h.k1, h.k2, h.det,
                             game.sell_x((v->>'seg_biz_a')::float8 - (v->>'seg_biz_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_biz')::float8 + (v->>'conn_detour_biz')::float8 * (h.det - 1)), v_lam) as xb,
                             game.sell_x((v->>'seg_lei_a')::float8 - (v->>'seg_lei_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_lei')::float8 + (v->>'conn_detour_lei')::float8 * (h.det - 1)), v_lam) as xl,
                             game.sell_x((v->>'seg_bud_a')::float8 - (v->>'seg_bud_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_bud')::float8 + (v->>'conn_detour_bud')::float8 * (h.det - 1)), v_lam) as xu,
                             game.sell_x((v->>'seg_biz_a')::float8 - (v->>'seg_biz_price')::float8 * (v_ratio2 * v_psx + (1 - v_psx) + (v->>'conn_stop_biz')::float8 + (v->>'conn_detour_biz')::float8 * (h.det - 1)), v_lam) as xb2,
                             game.sell_x((v->>'seg_lei_a')::float8 - (v->>'seg_lei_price')::float8 * (v_ratio2 * v_psx + (1 - v_psx) + (v->>'conn_stop_lei')::float8 + (v->>'conn_detour_lei')::float8 * (h.det - 1)), v_lam) as xl2,
                             game.sell_x((v->>'seg_bud_a')::float8 - (v->>'seg_bud_price')::float8 * (v_ratio2 * v_psx + (1 - v_psx) + (v->>'conn_stop_bud')::float8 + (v->>'conn_detour_bud')::float8 * (h.det - 1)), v_lam) as xu2
                        from (select case when m1.a = v_a then m1.b else m1.a end as hub, m1.km as k1, m2.km as k2, (m1.km + m2.km)::float8 / m.km as det
                                from public.markets m1
                                join public.markets m2 on v_b in (m2.a, m2.b)
                                 and case when m2.a = v_b then m2.b else m2.a end = case when m1.a = v_a then m1.b else m1.a end
                               where v_a in (m1.a, m1.b) and m1.km >= v_leg and m2.km >= v_leg and m1.km + m2.km <= v_det * m.km) h) z
                join public.airports ap on ap.iata = z.hub) q),
    -- this sector as one flight of a connection: the pairs that flowed over it in the last four flown weeks (both ways)
    'flows', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'pair', q.a || '-' || q.b, 'change_at', q.hub,
                'travellers', round((2 * q.n)::numeric, 1), 'money_here', round(2 * q.rev)) order by q.n desc, q.a, q.b)
        from (select al.code, c.a, c.b, c.hub, sum(c.bk_b + c.bk_l + c.bk_u) as n,
                     sum(case when r.id = c.r1 then c.rev1 else c.rev2 end) as rev
                from public.connection_weeks c
                join public.routes r on r.id in (c.r1, c.r2) and least(r.origin, r.dest) = v_a and greatest(r.origin, r.dest) = v_b
                join public.airlines al on al.id = c.airline_id
               where c.world_id = p_world and c.week between v_now - 4 and v_now - 1
               group by al.code, c.a, c.b, c.hub order by 5 desc limit 12) q), '[]'::jsonb));
end $function$;

-- game.action_text
CREATE OR REPLACE FUNCTION game.action_text(p_text text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare m text[]; v numeric; t text := p_text;
begin
  for m in select regexp_matches(p_text, '\{(inr|n|pct):([a-z_0-9]+)\}', 'g') loop
    v := game.param(m[2]);
    if v is null then raise exception 'The register names a game value that does not exist: %', m[2]; end if;
    t := replace(t, '{' || m[1] || ':' || m[2] || '}',
           case m[1] when 'inr' then game.inr_text(v) when 'pct' then round(100 * v)::text || '%' else rtrim(rtrim(to_char(v, 'FM999999990.00'), '0'), '.') end);   -- 0073: decimals kept (1.7 was written as 2)
  end loop;
  return t;
end $function$;

-- ---------- the register and the playbook ----------
update public.player_actions
   set does = 'Lets travellers who change planes at a base use this route as one flight of their journey. on: sell them or not. conn_share: the share of the route''s seats they may take (0 to 1; the card offers 0.1, 0.3 and 0.6). Their price is never set by hand: autopilot splits what flying the city pair direct costs between the two flights by distance, and each flight takes its own cut off its part, the share of its seats it expects to fly empty, at most {pct:conn_cut_max}. A flight takes a connecting traveller only while its part covers what the seat is worth. A connection may be at most {n:conn_calc_detour} times as long as flying direct. More travellers on thin routes and fuller aircraft, against local travellers turned away on full ones; a late first flight makes them miss the second (compensation, brand). The app offers four settings and shows what each would bring before one is saved: Nonstop only (on false); Locals first (conn_share 0.1); Balanced (0.3); Feed the network (0.6). Recommend one of the four.',
       fields = (select jsonb_agg(f order by o) from jsonb_array_elements(fields) with ordinality x(f, o) where f->>'name' <> 'conn_pct')
 where fn = 'set_network';

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, left(p.body, strpos(p.body, E'\n\n## 16. ') - 1)
  || E'\n\n## 16. What a connection costs (this replaces what sections 14 and 15 say about its price)\n\n'
  || 'A connection''s price is worked out by autopilot every week, never set by hand. What flying the city pair direct costs (its cheapest nonstop, or its reference fare where nobody flies it) is split between the two flights by distance. Each flight then takes its own cut off its part: the share of its seats autopilot expects to fly empty, up to a limit (the limit and the longest way round are given with set_network in the look-up actions). A flight takes the traveller only while its part covers what its seat is worth. So a flight that fills by itself gives no cut and takes few connecting travellers, and a flight that would leave half empty gives its part at half price. The route''s setting (set_network) now says only how many of its seats connecting travellers may take: none, 1, 3 or 6 in 10. Evidence before advising a setting: the route''s load and travellers turned away (look-ups routes and selling) and its connecting travellers (look-up chair). More seats for them where seats fly empty; fewer where local travellers are turned away. You cannot run the card''s quote (See what each brings): tell the player to press it before choosing, and tag advice given without it Likely at most.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
