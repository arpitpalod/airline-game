-- Migration 0077 (spec 14.66; the owner, 15 Dec 2026, 00:12 IST, on the travellers counted twice that the books of
-- 0076 found: "correct it. And many more to come"). ONE RULE CHANGES; the fingerprint is new and recorded.
--   Before: a connection sold its whole week's travellers on the week's first day. Inside rm_near_weeks the nonstops
--   sell a seventh of the week's travellers a day, and on the six later days the connection was taken out of the
--   choice, so the travellers it had already carried were sold to again (0076's market_week_history.extra).
--   Now: a connection sells as its flights do: the whole week at once while the flight week is rm_near_weeks or more
--   out, a seventh a day inside it. It stays in the travellers' choice all week, at the fare, the cut and the
--   open-or-closed worked out on the week's first day (0073), and takes seats day by day from what its two flights
--   have left. A city pair joined by connection only sells the same way. Nobody is counted twice:
--   look = ns + cx + out + none + away, type by type, and market_week_history.extra is 0 from now on.
--   game.rm_connect (the day's share, and the connecting seats sold counted as it goes), game.rm_sell (the connection
--   step on each of the seven days), public.connection_quote (its copy of the step: PATCH BOTH). The records of 0072
--   and 0076 move out of game.rm_sell: game.rm_connect_note keeps the week's running count on pg_temp._cn2 after each
--   day's connections, and game.rm_connect_write writes it once at the week's end.

-- The week's running count of each connection, a day at a time: who chose it and who it had seats for. On the week's
-- first day also the city pairs nobody flies nonstop: they have no booking step of their own, and what they are
-- offered does not change in the week, so their week's travellers who took an airline outside the world and those who
-- booked nothing are counted here once (0076's count; fenced: recording never stops a world).
create or replace function game.rm_connect_note(p_first boolean) returns void
language plpgsql set search_path = '' set jit = off as $$
declare g record;
begin
  update pg_temp._cn2 c set
    ask_b = c.ask_b + c.db, ask_l = c.ask_l + c.dl, ask_u = c.ask_u + c.du,
    got_b = c.got_b + c.db * c.f, got_l = c.got_l + c.dl * c.f, got_u = c.got_u + c.du * c.f
   where c.open_ and c.db + c.dl + c.du > 0;
  if p_first and to_regclass('pg_temp._mh') is not null then
    begin
      select * into g from pg_temp._g;
      update pg_temp._mh h set
        out_b = q.ab * game.sell_k(q.sbt, g.nest_lambda) * q.ob_, out_l = q.al * game.sell_k(q.slt, g.nest_lambda) * q.ol,
        out_u = q.au * game.sell_k(q.sut, g.nest_lambda) * q.ou,
        none_b = q.ab * (1 - game.sell_k(q.sbt, g.nest_lambda) * q.sbt), none_l = q.al * (1 - game.sell_k(q.slt, g.nest_lambda) * q.slt),
        none_u = q.au * (1 - game.sell_k(q.sut, g.nest_lambda) * q.sut)
        from pg_temp._m2 q
       where q.conly and q.a = h.a and q.b = h.b and q.week = h.week;
    exception when others then
      raise warning 'sales history (city pairs by connection only) not counted: %', sqlerrm;
    end;
  end if;
end $$;
revoke all on function game.rm_connect_note(boolean) from public, anon, authenticated;

-- What the week's connections sold, written once at the week's end: the running total of 0072 (connection_weeks) and,
-- since 0076, the week of selling by itself (connection_week_history) and the city pairs' count of it (pg_temp._mh).
-- Everything of 0076 is fenced.
create or replace function game.rm_connect_write(p_world uuid, p_sell_week int) returns void
language plpgsql set search_path = '' set jit = off as $$
begin
  insert into public.connection_weeks (world_id, airline_id, a, b, hub, week, r1, r2, bk_b, bk_l, bk_u, rev1, rev2)
  select p_world, c.airline_id, c.a, c.b, c.hub, c.week, c.r1, c.r2, c.got_b, c.got_l, c.got_u,
         (c.got_b + c.got_l + c.got_u) * c.p1, (c.got_b + c.got_l + c.got_u) * c.p2
    from pg_temp._cn2 c where c.got_b + c.got_l + c.got_u > 0
  on conflict (world_id, airline_id, a, b, hub, week) do update
    set bk_b = public.connection_weeks.bk_b + excluded.bk_b, bk_l = public.connection_weeks.bk_l + excluded.bk_l,
        bk_u = public.connection_weeks.bk_u + excluded.bk_u, rev1 = public.connection_weeks.rev1 + excluded.rev1,
        rev2 = public.connection_weeks.rev2 + excluded.rev2, r1 = excluded.r1, r2 = excluded.r2;
  begin
    insert into public.connection_week_history (airline_id, a, b, hub, week, sell_week, ask_b, ask_l, ask_u, bk_b, bk_l, bk_u, rev1, rev2, fare, pair_fare)
    select c.airline_id, c.a, c.b, c.hub, c.week, p_sell_week, sum(c.ask_b), sum(c.ask_l), sum(c.ask_u), sum(c.got_b), sum(c.got_l), sum(c.got_u),
           sum((c.got_b + c.got_l + c.got_u) * c.p1 * r1.fxm), sum((c.got_b + c.got_l + c.got_u) * c.p2 * r2.fxm),
           round(min(c.p1 + c.p2))::int, round(min(c.pfare))::int
      from pg_temp._cn2 c
      join pg_temp._r2 r1 on r1.route_id = c.r1 and r1.week = c.week
      join pg_temp._r2 r2 on r2.route_id = c.r2 and r2.week = c.week
     where c.open_ and c.ask_b + c.ask_l + c.ask_u > 0
     group by c.airline_id, c.a, c.b, c.hub, c.week
    on conflict (airline_id, a, b, hub, week, sell_week) do nothing;
    if to_regclass('pg_temp._mh') is not null then
      update pg_temp._mh h set
        cx_b = s.gb, cx_l = s.gl, cx_u = s.gu,
        away_b = h.away_b + s.ab - s.gb, away_l = h.away_l + s.al - s.gl, away_u = h.away_u + s.au - s.gu,
        rev_cx = s.rev
        from (select c.a, c.b, c.week, sum(c.ask_b) as ab, sum(c.ask_l) as al, sum(c.ask_u) as au,
                     sum(c.got_b) as gb, sum(c.got_l) as gl, sum(c.got_u) as gu,
                     sum((c.got_b + c.got_l + c.got_u) * (c.p1 * r1.fxm + c.p2 * r2.fxm)) as rev
                from pg_temp._cn2 c
                join pg_temp._r2 r1 on r1.route_id = c.r1 and r1.week = c.week
                join pg_temp._r2 r2 on r2.route_id = c.r2 and r2.week = c.week
               where c.open_ and c.ask_b + c.ask_l + c.ask_u > 0
               group by c.a, c.b, c.week) s
       where s.a = h.a and s.b = h.b and s.week = h.week;
    end if;
  exception when others then
    raise warning 'sales history (connections) not written for week %: %', p_sell_week, sqlerrm;
  end;
end $$;
revoke all on function game.rm_connect_write(uuid, int) from public, anon, authenticated;

-- game.rm_connect
CREATE OR REPLACE FUNCTION game.rm_connect()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare g record;
begin
  select * into g from pg_temp._g;
  update pg_temp._cn2 c set
    -- 0077: the step's share of the week's travellers, as its flights sell: all of them while the flight week sells
    -- by the week, a seventh a day inside rm_near_weeks (dw is 7 or 1; a quote's slices likewise)
    -- Less than a million-millionth of a traveller is none (and below, less than a millionth of a seat is no room):
    -- such a sliver of a sliver, shared out among connections, is too small for a stored figure to hold.
    db = case when q.ab * r1.dw / 7 * c.xb * game.sell_k(q.sbt, g.nest_lambda) >= 1e-12 then q.ab * r1.dw / 7 * c.xb * game.sell_k(q.sbt, g.nest_lambda) else 0 end,
    dl = case when q.al * r1.dw / 7 * c.xl * game.sell_k(q.slt, g.nest_lambda) >= 1e-12 then q.al * r1.dw / 7 * c.xl * game.sell_k(q.slt, g.nest_lambda) else 0 end,
    du = case when q.au * r1.dw / 7 * c.xu * game.sell_k(q.sut, g.nest_lambda) >= 1e-12 then q.au * r1.dw / 7 * c.xu * game.sell_k(q.sut, g.nest_lambda) else 0 end,
    f = 0
    from pg_temp._m2 q, pg_temp._r2 r1
   where q.a = c.a and q.b = c.b and q.week = c.week and r1.route_id = c.r1 and r1.week = c.week;
  with legroom as (
    select v.r, c0.week,
           case when least(min(r.re), min(r.cshare * r.cap_e - r.s_cx)) < 1e-6 then 0   -- 0077: no room worth the name
                else least(1, least(min(r.re), min(r.cshare * r.cap_e - r.s_cx)) / nullif(sum(c0.db + c0.dl + c0.du), 0)) end as f
      from pg_temp._cn2 c0 cross join lateral (values (c0.r1), (c0.r2)) v(r)
      join pg_temp._r2 r on r.route_id = v.r and r.week = c0.week
     where c0.db + c0.dl + c0.du > 0
     group by v.r, c0.week)
  update pg_temp._cn2 c set f = least(coalesce(f1.f, 0), coalesce(f2.f, 0))
    from legroom f1, legroom f2
   where f1.r = c.r1 and f1.week = c.week and f2.r = c.r2 and f2.week = c.week;
  update pg_temp._r2 r set g_cxb = r.g_cxb + s.b, g_cxl = r.g_cxl + s.l, g_cxu = r.g_cxu + s.u,
         rev_cx = r.rev_cx + s.rev, rev_e = r.rev_e + s.rev, re = greatest(0, r.re - s.b - s.l - s.u),
         s_cx = r.s_cx + s.b + s.l + s.u   -- 0077: the connecting seats sold so far, for the next day's room
    from (select v.r, c.week, sum(c.db * c.f) as b, sum(c.dl * c.f) as l, sum(c.du * c.f) as u, sum((c.db + c.dl + c.du) * c.f * v.p) as rev
            from pg_temp._cn2 c cross join lateral (values (c.r1, c.p1), (c.r2, c.p2)) v(r, p)
           where c.f > 0 group by v.r, c.week) s
   where s.r = r.route_id and s.week = r.week;
end $function$;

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
  -- 0076: the city pairs' own count of this week of selling, for the books (game.rm_book adds each step's; game.rm_levels
  -- writes it). Read by nothing in the engine, and fenced: recording must never stop a world.
  begin
    drop table if exists pg_temp._mh;
    create temp table _mh on commit drop as
    select q.a, q.b, q.week, q.conly, q.n >= v_near as far, q.ab as look_b, q.al as look_l, q.au as look_u,
           0::float8 as ns_b, 0::float8 as ns_l, 0::float8 as ns_u, 0::float8 as cx_b, 0::float8 as cx_l, 0::float8 as cx_u,
           0::float8 as out_b, 0::float8 as out_l, 0::float8 as out_u, 0::float8 as none_b, 0::float8 as none_l, 0::float8 as none_u,
           0::float8 as away_b, 0::float8 as away_l, 0::float8 as away_u, 0::float8 as extra_b, 0::float8 as extra_l, 0::float8 as extra_u,
           0::float8 as rev_cx
      from pg_temp._m2 q;
    create index on pg_temp._mh (a, b, week);
  exception when others then
    raise warning 'sales history (city pairs) not started for week %: %', v_w, sqlerrm;
    drop table if exists pg_temp._mh;
  end;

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
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f,
         0::float8 as ask_b, 0::float8 as ask_l, 0::float8 as ask_u, 0::float8 as got_b, 0::float8 as got_l, 0::float8 as got_u   -- 0077: the week's running count
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;

  -- ---------- seven days of selling ----------
  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections are priced and opened or closed on this day for the week, and sell as their flights
  -- do (0077: a seventh a day inside rm_near_weeks; before it the whole week on this day)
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
  perform game.rm_connect_note(true);   -- 0077: the week's running count of each connection (written at the week's end)
  perform game.rm_book();

  -- far flight weeks are done for the week: set them aside
  drop table if exists pg_temp._r2f;
  create temp table _r2f on commit drop as select * from pg_temp._r2 where dw > 1;
  delete from pg_temp._r2 where dw > 1;
  drop table if exists pg_temp._b2f;
  create temp table _b2f on commit drop as select b.* from pg_temp._b2 b join pg_temp._r2f f on f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._b2 b using pg_temp._r2f f where f.route_id = b.route_id and f.week = b.week;
  -- 0077: connections stay in the travellers' choice all week. A city pair joined by connection only goes on selling
  -- inside rm_near_weeks; the connections of far flight weeks are done for the week like their flights.
  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week)
    and not (q.conly and q.n < v_near);
  update pg_temp._cn2 c set db = 0, dl = 0, du = 0, f = 0
   where not exists (select 1 from pg_temp._m2 q where q.a = c.a and q.b = c.b and q.week = c.week);

  -- days two to seven: near flight weeks only, priced each morning
  for t in 1..6 loop
    update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - (p_day + t) >= saver_days;
    perform game.rm_attract();
    perform game.rm_price(t, false);
    perform game.rm_attract();
    perform game.rm_oracle(t);   -- 0056
    perform game.rm_connect();   -- 0077: the day's seventh of the connections' travellers, at the week's fares
    perform game.rm_connect_note(false);
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
  perform game.rm_connect_write(p_world, v_w);   -- 0072, 0076: what the week's connections sold, kept (0077: once, at the week's end)
  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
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
        if d = 0 then   -- connections are priced and opened or closed on a week's first slice, as game.rm_sell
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
        perform game.rm_connect();   -- 0077: a slice of the week's travellers on every slice, as game.rm_sell
        perform game.rm_book();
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

do $$ begin
  if exists (select 1 from game.register_gaps()) then
    raise exception 'A player''s function has no row in the register: %', (select string_agg(fn, ', ') from game.register_gaps()); end if;
  if exists (select 1 from game.lookup_gaps()) then
    raise exception 'The consultant''s list has a gap: %', (select string_agg(x::text, ', ') from game.lookup_gaps() x); end if;
end $$;
