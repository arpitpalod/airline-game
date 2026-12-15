# Migration 0077: connections sell day by day inside rm_near_weeks, like the nonstops (spec 14.66).
# Build: python3 -I tools/fnpatch.py tools/patches/0077_connections_by_day.py supabase/migrations/0077_connections_by_day.sql
# (delete the migration file first).

HEAD = r"""-- Migration 0077 (spec 14.66; the owner, 15 Dec 2026, 00:12 IST, on the travellers counted twice that the books of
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
"""

OLD_NOTE = """  -- 0072: what each connection sold this week, kept for the data bank (read by nothing in the engine)
  insert into public.connection_weeks (world_id, airline_id, a, b, hub, week, r1, r2, bk_b, bk_l, bk_u, rev1, rev2)
  select p_world, c.airline_id, c.a, c.b, c.hub, c.week, c.r1, c.r2, c.db * c.f, c.dl * c.f, c.du * c.f,
         (c.db + c.dl + c.du) * c.f * c.p1, (c.db + c.dl + c.du) * c.f * c.p2
    from pg_temp._cn2 c where c.f > 0 and c.db + c.dl + c.du > 0
  on conflict (world_id, airline_id, a, b, hub, week) do update
    set bk_b = public.connection_weeks.bk_b + excluded.bk_b, bk_l = public.connection_weeks.bk_l + excluded.bk_l,
        bk_u = public.connection_weeks.bk_u + excluded.bk_u, rev1 = public.connection_weeks.rev1 + excluded.rev1,
        rev2 = public.connection_weeks.rev2 + excluded.rev2, r1 = excluded.r1, r2 = excluded.r2;
  -- 0076: the same week of selling kept by itself (who chose the connection, who it had seats for, its fare and the
  -- pair's own, the money as each route takes it), and the city pair's count of it. A city pair nobody flies nonstop
  -- sells its whole week here: those who took an airline outside the world and those who booked nothing are counted
  -- now. Where a nonstop sells day by day (inside rm_near_weeks), the connection's travellers of the six later days
  -- are not taken off the nonstops' days: extra.
  begin
    insert into public.connection_week_history (airline_id, a, b, hub, week, sell_week, ask_b, ask_l, ask_u, bk_b, bk_l, bk_u, rev1, rev2, fare, pair_fare)
    select c.airline_id, c.a, c.b, c.hub, c.week, v_w, sum(c.db), sum(c.dl), sum(c.du), sum(c.db * c.f), sum(c.dl * c.f), sum(c.du * c.f),
           sum((c.db + c.dl + c.du) * c.f * c.p1 * r1.fxm), sum((c.db + c.dl + c.du) * c.f * c.p2 * r2.fxm),
           round(min(c.p1 + c.p2))::int, round(min(c.pfare))::int
      from pg_temp._cn2 c
      join pg_temp._r2 r1 on r1.route_id = c.r1 and r1.week = c.week
      join pg_temp._r2 r2 on r2.route_id = c.r2 and r2.week = c.week
     where c.open_ and c.db + c.dl + c.du > 0
     group by c.airline_id, c.a, c.b, c.hub, c.week
    on conflict (airline_id, a, b, hub, week, sell_week) do nothing;
    if to_regclass('pg_temp._mh') is not null then
      update pg_temp._mh h set
        cx_b = s.bb, cx_l = s.bl, cx_u = s.bu,
        away_b = h.away_b + s.ab - s.bb, away_l = h.away_l + s.al - s.bl, away_u = h.away_u + s.au - s.bu,
        extra_b = case when h.conly or h.far then 0 else 6.0 / 7 * s.ab end,
        extra_l = case when h.conly or h.far then 0 else 6.0 / 7 * s.al end,
        extra_u = case when h.conly or h.far then 0 else 6.0 / 7 * s.au end,
        rev_cx = s.rev
        from (select c.a, c.b, c.week, sum(c.db) as ab, sum(c.dl) as al, sum(c.du) as au,
                     sum(c.db * c.f) as bb, sum(c.dl * c.f) as bl, sum(c.du * c.f) as bu,
                     sum((c.db + c.dl + c.du) * c.f * (c.p1 * r1.fxm + c.p2 * r2.fxm)) as rev
                from pg_temp._cn2 c
                join pg_temp._r2 r1 on r1.route_id = c.r1 and r1.week = c.week
                join pg_temp._r2 r2 on r2.route_id = c.r2 and r2.week = c.week
               where c.open_ and c.db + c.dl + c.du > 0
               group by c.a, c.b, c.week) s
       where s.a = h.a and s.b = h.b and s.week = h.week;
      update pg_temp._mh h set
        out_b = q.ab * game.sell_k(q.sbt, g.nest_lambda) * q.ob_, out_l = q.al * game.sell_k(q.slt, g.nest_lambda) * q.ol,
        out_u = q.au * game.sell_k(q.sut, g.nest_lambda) * q.ou,
        none_b = q.ab * (1 - game.sell_k(q.sbt, g.nest_lambda) * q.sbt), none_l = q.al * (1 - game.sell_k(q.slt, g.nest_lambda) * q.slt),
        none_u = q.au * (1 - game.sell_k(q.sut, g.nest_lambda) * q.sut)
        from pg_temp._m2 q
       where q.conly and q.a = h.a and q.b = h.b and q.week = h.week;
    end if;
  exception when others then
    raise warning 'sales history (connections) not written for week %: %', v_w, sqlerrm;
  end;
"""

PATCHES = [
    ('game.rm_connect', [
        # the day's share of the week's travellers: all of them while the flight week sells by the week, a seventh inside rm_near_weeks
        ("""    db = q.ab * c.xb * game.sell_k(q.sbt, g.nest_lambda), dl = q.al * c.xl * game.sell_k(q.slt, g.nest_lambda),
    du = q.au * c.xu * game.sell_k(q.sut, g.nest_lambda), f = 0
    from pg_temp._m2 q where q.a = c.a and q.b = c.b and q.week = c.week;
""",
         """    -- 0077: the step's share of the week's travellers, as its flights sell: all of them while the flight week sells
    -- by the week, a seventh a day inside rm_near_weeks (dw is 7 or 1; a quote's slices likewise)
    -- Less than a million-millionth of a traveller is none (and below, less than a millionth of a seat is no room):
    -- such a sliver of a sliver, shared out among connections, is too small for a stored figure to hold.
    db = case when q.ab * r1.dw / 7 * c.xb * game.sell_k(q.sbt, g.nest_lambda) >= 1e-12 then q.ab * r1.dw / 7 * c.xb * game.sell_k(q.sbt, g.nest_lambda) else 0 end,
    dl = case when q.al * r1.dw / 7 * c.xl * game.sell_k(q.slt, g.nest_lambda) >= 1e-12 then q.al * r1.dw / 7 * c.xl * game.sell_k(q.slt, g.nest_lambda) else 0 end,
    du = case when q.au * r1.dw / 7 * c.xu * game.sell_k(q.sut, g.nest_lambda) >= 1e-12 then q.au * r1.dw / 7 * c.xu * game.sell_k(q.sut, g.nest_lambda) else 0 end,
    f = 0
    from pg_temp._m2 q, pg_temp._r2 r1
   where q.a = c.a and q.b = c.b and q.week = c.week and r1.route_id = c.r1 and r1.week = c.week;
"""),
        ("""           least(1, greatest(0, least(min(r.re), min(r.cshare * r.cap_e - r.s_cx))) / nullif(sum(c0.db + c0.dl + c0.du), 0)) as f
""",
         """           case when least(min(r.re), min(r.cshare * r.cap_e - r.s_cx)) < 1e-6 then 0   -- 0077: no room worth the name
                else least(1, least(min(r.re), min(r.cshare * r.cap_e - r.s_cx)) / nullif(sum(c0.db + c0.dl + c0.du), 0)) end as f
"""),
        # the connecting seats sold count as they go, so the next day's room is what is left
        ("""         rev_cx = r.rev_cx + s.rev, rev_e = r.rev_e + s.rev, re = greatest(0, r.re - s.b - s.l - s.u)
""",
         """         rev_cx = r.rev_cx + s.rev, rev_e = r.rev_e + s.rev, re = greatest(0, r.re - s.b - s.l - s.u),
         s_cx = r.s_cx + s.b + s.l + s.u   -- 0077: the connecting seats sold so far, for the next day's room
"""),
    ]),
    ('game.rm_sell', [
        ("""  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections sell the whole week's on this day, at their routes' fares and bid prices then
""",
         """  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections are priced and opened or closed on this day for the week, and sell as their flights
  -- do (0077: a seventh a day inside rm_near_weeks; before it the whole week on this day)
"""),
        (OLD_NOTE,
         """  perform game.rm_connect_note(true);   -- 0077: the week's running count of each connection (written at the week's end)
"""),
        ("""         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
""",
         """         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f,
         0::float8 as ask_b, 0::float8 as ask_l, 0::float8 as ask_u, 0::float8 as got_b, 0::float8 as got_l, 0::float8 as got_u   -- 0077: the week's running count
    from legs l1
"""),
        ("""  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
""",
         """  perform game.rm_connect_write(p_world, v_w);   -- 0072, 0076: what the week's connections sold, kept (0077: once, at the week's end)
  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
"""),
        ("""  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
  update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0;   -- connections sold on day one
""",
         """  -- 0077: connections stay in the travellers' choice all week. A city pair joined by connection only goes on selling
  -- inside rm_near_weeks; the connections of far flight weeks are done for the week like their flights.
  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week)
    and not (q.conly and q.n < v_near);
  update pg_temp._cn2 c set db = 0, dl = 0, du = 0, f = 0
   where not exists (select 1 from pg_temp._m2 q where q.a = c.a and q.b = c.b and q.week = c.week);
"""),
        ("""    perform game.rm_oracle(t);   -- 0056
    perform game.rm_book();
  end loop;
""",
         """    perform game.rm_oracle(t);   -- 0056
    perform game.rm_connect();   -- 0077: the day's seventh of the connections' travellers, at the week's fares
    perform game.rm_connect_note(false);
    perform game.rm_book();
  end loop;
"""),
    ]),
    ('public.connection_quote', [
        ("""        if d = 0 then   -- connections sell the whole week's travellers on its first day, as game.rm_sell
""",
         """        if d = 0 then   -- connections are priced and opened or closed on a week's first slice, as game.rm_sell
"""),
        ("""        if d = 0 then perform game.rm_connect(); end if;
""",
         """        perform game.rm_connect();   -- 0077: a slice of the week's travellers on every slice, as game.rm_sell
"""),
        ("""        if d = 0 then update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0; end if;
""",
         """"""),
    ]),
]

TAIL = r"""
do $$ begin
  if exists (select 1 from game.register_gaps()) then
    raise exception 'A player''s function has no row in the register: %', (select string_agg(fn, ', ') from game.register_gaps()); end if;
  if exists (select 1 from game.lookup_gaps()) then
    raise exception 'The consultant''s list has a gap: %', (select string_agg(x::text, ', ') from game.lookup_gaps() x); end if;
end $$;
"""
