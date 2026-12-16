-- Migration 0082 (spec 14.69; the owner, 15 Dec 2026, 12:59 IST: "can we not have dynamic pricing for each seat while
-- the average final fare is shown on the frontend. The audit log is maintained for which fare sold how many seats for
-- each airline, each sector, each departure week, each booking week [...] fair and traceable to the flight-fare-seat
-- sold level, not on day level"; 18:31 IST, on what makes the fare step: "keep it today's", and "Please go ahead"):
-- THE FARE-BY-FARE RECORD. No game rule changes: nothing here is read by the engine, and the fingerprint does not move.
--   Inside a week of selling the engine sets a flight week's fares again before each of its steps (seven for a flight
--   week less than rm_near_weeks out, one for a later one) and sells the step's travellers at them. Until now only the
--   week's totals and the fares of its last step were kept (route_week_history).
--   New: public.route_week_fares, a line per route, flight week, week of selling and fare: the fares on sale, the seats
--   each sold, the connecting seats, and the money the engine booked. Steps that sold at the same fares are one line.
--   How it is made: after each step's booking, game.rm_fares_note copies each flight week's fares and its running
--   sums of the week into a working table; game.rm_fares_write takes each step's own sales as the difference from the
--   step before and writes the week once. Neither changes anything the engine reads.
--   The books (public.admin_books) get two lines: the seats sold fare by fare against the routes' bookings, and each
--   fare times its seats against the ticket money. Old lines move to files like the other week-by-week rows (kind
--   'fares', history_keep_weeks_fares; the edge function `archive` version 2 moves any kind it is given).
--   For players: public.chair_picture gives the average fare paid in each week of selling (ticket money over
--   travellers) in place of the fare on sale at the week's end. For admins: the data bank shows each week's lines.
--   Recording must never stop a world: every statement that records is fenced, and a failure is a warning in the log.

insert into public.game_params (key, num, note) values
('history_keep_weeks_fares', 13, 'weeks after it flies that a flight week''s fare-by-fare lines stay in the database; older ones move to a file (0082)');

-- ---------- which fare sold how many seats ----------
-- One way, as route_weeks. Small types on purpose: this table grows (up to seven lines where route_week_history has one).
create table public.route_week_fares (
  route_id   uuid not null references public.routes on delete cascade,
  week       int not null,          -- the flight week
  sell_week  int not null,          -- the week of selling
  step       smallint not null,     -- the first of the week's steps these fares were on sale in (1 to 7)
  steps      smallint not null,     -- how many of the week's steps sold at them (they need not follow one another)
  fare_s     real,                  -- the Saver fare (null: Saver was closed)
  fare_f     real not null,         -- the Flexi fare
  fare_b     real,                  -- the business cabin's fare (null: no business cabin)
  n_s        real not null,         -- seats sold at each
  n_f        real not null,
  n_b        real not null,
  n_cx       real not null,         -- connecting travellers seated in these steps (their fare is the connection's own)
  money      real not null,         -- the ticket money the engine booked for n_s, n_f and n_b
  money_cx   real not null,         -- this route's part of the connecting travellers' money
  fxm        real not null,         -- money over fares: 1, or the rupee's effect on tickets sold abroad (0026)
  primary key (route_id, week, sell_week, step));
create index route_week_fares_sell_week on public.route_week_fares using brin (sell_week);
alter table public.route_week_fares enable row level security;
revoke all on public.route_week_fares from anon, authenticated;
grant select on public.route_week_fares to authenticated;
create policy read_own on public.route_week_fares for select to authenticated
  using (route_id in (select r.id from public.routes r join public.airlines a on a.id = r.airline_id where a.user_id = (select auth.uid())));
create policy read_admin on public.route_week_fares for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- After a step's booking: each flight week's fares as that step sold at them, and its running sums of the week.
-- Only inside a real week of selling (game.rm_sell makes pg_temp._fs; a quote has none).
create or replace function game.rm_fares_note(p_step int) returns void
language plpgsql set search_path to '' as $$
begin
  if to_regclass('pg_temp._fs') is null then return; end if;
  begin
    insert into pg_temp._fs (route_id, week, step, sopen, hasb, ps, pf, pb, fxm, c_s, c_f, c_b, c_cx, m_ns, m_cx)
    select r.route_id, r.week, p_step, r.sopen, r.sb > 0, r.ps, r.pf, r.pb, r.fxm,
           r.g_bs + r.g_ls + r.g_us, r.g_bf + r.g_lf + r.g_uf, r.g_bb, r.g_cxb + r.g_cxl + r.g_cxu,
           r.rev_e - r.rev_cx + r.rev_b, r.rev_cx
      from pg_temp._r2 r;
  exception when others then
    raise warning 'fare record: step % not noted: %', p_step, sqlerrm;
  end;
end $$;

-- The week's lines, written once. A step's own sales are its running sums less the step's before; the steps that sold
-- at the same fares are one line, whether or not they follow one another (the record is by fare, not by time); a line
-- that sold nothing is not kept. Less than 1e-30 of a seat or a rupee is none (a stored figure of this size cannot
-- hold less: the lesson of 0077).
create or replace function game.rm_fares_write(p_world uuid, p_sell_week int) returns void
language plpgsql set search_path to '' as $$
begin
  if to_regclass('pg_temp._fs') is null then return; end if;
  begin
    insert into public.route_week_fares (route_id, week, sell_week, step, steps, fare_s, fare_f, fare_b, n_s, n_f, n_b, n_cx, money, money_cx, fxm)
    with d as (
      select f.route_id, f.week, f.step, f.fxm,
             (case when f.sopen then f.ps end)::real as fs, f.pf::real as ff, (case when f.hasb then f.pb end)::real as fb,
             greatest(0, f.c_s - coalesce(lag(f.c_s) over w, 0)) as n_s, greatest(0, f.c_f - coalesce(lag(f.c_f) over w, 0)) as n_f,
             greatest(0, f.c_b - coalesce(lag(f.c_b) over w, 0)) as n_b, greatest(0, f.c_cx - coalesce(lag(f.c_cx) over w, 0)) as n_cx,
             greatest(0, f.m_ns - coalesce(lag(f.m_ns) over w, 0)) as m_ns, greatest(0, f.m_cx - coalesce(lag(f.m_cx) over w, 0)) as m_cx
        from pg_temp._fs f
      window w as (partition by f.route_id, f.week order by f.step))
    select g.route_id, g.week, p_sell_week, min(g.step) + 1, count(*), g.fs, g.ff, g.fb,
           (case when sum(g.n_s) < 1e-30 then 0 else sum(g.n_s) end)::real, (case when sum(g.n_f) < 1e-30 then 0 else sum(g.n_f) end)::real,
           (case when sum(g.n_b) < 1e-30 then 0 else sum(g.n_b) end)::real, (case when sum(g.n_cx) < 1e-30 then 0 else sum(g.n_cx) end)::real,
           (case when sum(g.m_ns) * max(g.fxm) < 1e-30 then 0 else sum(g.m_ns) * max(g.fxm) end)::real,
           (case when sum(g.m_cx) * max(g.fxm) < 1e-30 then 0 else sum(g.m_cx) * max(g.fxm) end)::real, max(g.fxm)::real
      from d g
     group by g.route_id, g.week, g.fs, g.ff, g.fb
    having sum(g.n_s + g.n_f + g.n_b + g.n_cx) >= 1e-30
    on conflict (route_id, week, sell_week, step) do nothing;
  exception when others then
    raise warning 'fare record not written for week %: %', p_sell_week, sqlerrm;
  end;
  drop table if exists pg_temp._fs;
end $$;
revoke all on function game.rm_fares_note(int), game.rm_fares_write(uuid, int) from public, anon, authenticated;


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

  -- 0082: the fare-by-fare record of this week of selling: each step's fares and running sums (game.rm_fares_note),
  -- written once at the week's end (game.rm_fares_write). Read by nothing in the engine, and fenced.
  begin
    drop table if exists pg_temp._fs;
    create temp table _fs (route_id uuid, week int, step int, sopen boolean, hasb boolean, ps float8, pf float8, pb float8, fxm float8,
      c_s float8, c_f float8, c_b float8, c_cx float8, m_ns float8, m_cx float8) on commit drop;
  exception when others then
    raise warning 'fare record not started for week %: %', v_w, sqlerrm;
    drop table if exists pg_temp._fs;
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
  perform game.rm_fares_note(0);   -- 0082: what this step sold, and at which fares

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
    perform game.rm_fares_note(t);   -- 0082
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
  perform game.rm_connect_write(p_world, v_w);   -- 0072, 0076: what the week's connections sold, kept (0077: once, at the week's end)
  perform game.rm_fares_write(p_world, v_w);   -- 0082: which fare sold how many seats, kept
  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
end $function$;

-- public.admin_books
CREATE OR REPLACE FUNCTION public.admin_books(p_world uuid, p_sell_week integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_s int; v_out jsonb;
begin
  perform game.require_admin();
  v_s := coalesce(p_sell_week, (select max(w.sell_week) from public.world_week_history w where w.world_id = p_world));
  if v_s is null then return jsonb_build_object('sell_week', null, 'lines', '[]'::jsonb); end if;
  with rt as (
    select coalesce(sum(h.b_bs + h.b_bf + h.b_bb + h.b_ls + h.b_lf + h.b_us + h.b_uf), 0)::float8 as ns,
           coalesce(sum(h.b_cb + h.b_cl + h.b_cu), 0)::float8 as cx,
           coalesce(sum(h.rev_e + h.rev_b), 0)::float8 as rev
      from public.route_week_history h join public.routes r on r.id = h.route_id
     where r.world_id = p_world and h.sell_week = v_s),
  jn as (
    select coalesce(sum(c.bk_b + c.bk_l + c.bk_u), 0)::float8 as bk
      from public.connection_week_history c join public.airlines al on al.id = c.airline_id
     where al.world_id = p_world and c.sell_week = v_s),
  mk as (
    select coalesce(sum(m.look_b + m.look_l + m.look_u), 0)::float8 as look, coalesce(sum(m.ns_b + m.ns_l + m.ns_u), 0)::float8 as ns,
           coalesce(sum(m.cx_b + m.cx_l + m.cx_u), 0)::float8 as cx, coalesce(sum(m.out_b + m.out_l + m.out_u), 0)::float8 as out_,
           coalesce(sum(m.none_b + m.none_l + m.none_u), 0)::float8 as none_, coalesce(sum(m.away_b + m.away_l + m.away_u), 0)::float8 as away,
           coalesce(sum(m.extra_b + m.extra_l + m.extra_u), 0)::float8 as extra, coalesce(sum(m.rev_ns + m.rev_cx), 0)::float8 as rev,
           count(distinct (m.a, m.b))::int as n
      from public.market_week_history m where m.world_id = p_world and m.sell_week = v_s),
  wd as (
    select coalesce(sum(w.look_b + w.look_l + w.look_u + w.ns_b + w.ns_l + w.ns_u + w.cx_b + w.cx_l + w.cx_u + w.out_b + w.out_l + w.out_u
                        + w.none_b + w.none_l + w.none_u + w.away_b + w.away_l + w.away_u), 0)::float8 as tot
      from public.world_week_history w where w.world_id = p_world and w.sell_week = v_s),
  -- 0082: the fare-by-fare lines of the same week of selling (none for a week sold before 0082: its two lines are left out)
  fr as (
    select coalesce(sum(f.n_s + f.n_f + f.n_b + f.n_cx), 0)::float8 as seats,
           coalesce(sum((coalesce(f.fare_s, 0)::float8 * f.n_s + f.fare_f::float8 * f.n_f + coalesce(f.fare_b, 0)::float8 * f.n_b) * f.fxm + f.money_cx), 0)::float8 as rev,
           count(*) as n
      from public.route_week_fares f join public.routes r on r.id = f.route_id
     where r.world_id = p_world and f.sell_week = v_s),
  lines_(ord, key, say, l, r) as (
    select 1, 'nonstop', 'Booked a nonstop: routes against city pairs', rt.ns, mk.ns from rt, mk
    union all select 2, 'connect_routes', 'Connecting travellers: journeys, two flights each, against routes', 2 * jn.bk, rt.cx from jn, rt
    union all select 3, 'connect_pairs', 'Connecting travellers: journeys against city pairs', jn.bk, mk.cx from jn, mk
    union all select 4, 'money', 'Ticket money: routes against city pairs', rt.rev, mk.rev from rt, mk
    union all select 5, 'world', 'City pairs against the world''s total', mk.look + mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away, wd.tot from mk, wd
    union all select 6, 'everyone', 'Everyone who looked: booked, flew with someone else, stayed home or found no seat',
                     mk.look + mk.extra, mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away from mk
    union all select 7, 'fare_seats', 'Seats sold, fare by fare, against the routes'' bookings', fr.seats, rt.ns + rt.cx from fr, rt where fr.n > 0
    union all select 8, 'fare_money', 'Each fare times its seats against the ticket money', fr.rev, rt.rev from fr, rt where fr.n > 0)
  select jsonb_build_object(
           'sell_week', v_s,
           'pairs', (select n from mk),
           'looked', (select round(look::numeric, 1) from mk),
           'booked', (select round((ns + cx)::numeric, 1) from mk),
           'counted_twice', (select round(extra::numeric, 1) from mk),
           'lines', (select jsonb_agg(jsonb_build_object('key', x.key, 'say', x.say, 'left', round(x.l::numeric, 1), 'right', round(x.r::numeric, 1),
                                        'ok', abs(x.l - x.r) <= 0.0005 * greatest(1, abs(x.l), abs(x.r))) order by x.ord) from lines_ x))
    into v_out;
  return v_out;
end $function$;

-- public.history_next2
CREATE OR REPLACE FUNCTION public.history_next2(p_limit integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'world', x.world_id, 'week', x.week, 'rows', x.n) order by x.week, x.world_id, x.kind), '[]'::jsonb)
    from (select y.kind, y.world_id, y.week, y.n
            from (select 'market'::text as kind, w.id as world_id, h.week, count(*) as n
                    from public.worlds w
                    join public.market_week_history h on h.world_id = w.id and h.week < game.week_of(w.game_day) - game.param('history_keep_weeks_pairs')::int
                   where w.status <> 'setup'
                   group by w.id, h.week
                  union all
                  select 'conn', w.id, h.week, count(*)
                    from public.worlds w
                    join public.airlines al on al.world_id = w.id
                    join public.connection_week_history h on h.airline_id = al.id and h.week < game.week_of(w.game_day) - game.param('history_keep_weeks_pairs')::int
                   where w.status <> 'setup'
                   group by w.id, h.week
                  union all   -- 0082: the fare-by-fare lines
                  select 'fares', w.id, f.week, count(*)
                    from public.worlds w
                    join public.routes r on r.world_id = w.id
                    join public.route_week_fares f on f.route_id = r.id and f.week < game.week_of(w.game_day) - game.param('history_keep_weeks_fares')::int
                   where w.status <> 'setup'
                   group by w.id, f.week) y
           order by y.week, y.world_id, y.kind
           limit greatest(1, coalesce(p_limit, game.param('history_batch')::int))) x;
$function$;

-- public.history_take2
CREATE OR REPLACE FUNCTION public.history_take2(p_kind text, p_world uuid, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cols text[]; v_real boolean[]; v_n int; v_csv text; v_head text;
begin
  if p_kind = 'market' then
    select array_agg(a.attname::text order by a.attnum), array_agg(a.atttypid = 'real'::regtype order by a.attnum) into v_cols, v_real
      from pg_attribute a where a.attrelid = 'public.market_week_history'::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'world_id';
    select count(*), string_agg(game.history_line(to_jsonb(h), v_cols, v_real), E'\n' order by h.a, h.b, h.sell_week) into v_n, v_csv
      from public.market_week_history h where h.world_id = p_world and h.week = p_week;
    v_head := array_to_string(v_cols, ',');
  elsif p_kind = 'conn' then
    select array_agg(a.attname::text order by a.attnum), array_agg(a.atttypid = 'real'::regtype order by a.attnum) into v_cols, v_real
      from pg_attribute a where a.attrelid = 'public.connection_week_history'::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'airline_id';
    select count(*), string_agg(al.code || ',' || game.history_line(to_jsonb(h), v_cols, v_real), E'\n' order by al.code, h.a, h.b, h.hub, h.sell_week) into v_n, v_csv
      from public.connection_week_history h join public.airlines al on al.id = h.airline_id
     where al.world_id = p_world and h.week = p_week;
    v_head := 'airline,' || array_to_string(v_cols, ',');
  elsif p_kind = 'fares' then   -- 0082
    select array_agg(a.attname::text order by a.attnum), array_agg(a.atttypid = 'real'::regtype order by a.attnum) into v_cols, v_real
      from pg_attribute a where a.attrelid = 'public.route_week_fares'::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'route_id';
    select count(*), string_agg(al.code || ',' || r.origin || ',' || r.dest || ',' || game.history_line(to_jsonb(f), v_cols, v_real), E'\n'
                                order by al.code, r.origin, r.dest, f.sell_week, f.step) into v_n, v_csv
      from public.route_week_fares f join public.routes r on r.id = f.route_id join public.airlines al on al.id = r.airline_id
     where r.world_id = p_world and f.week = p_week;
    v_head := 'airline,origin,dest,' || array_to_string(v_cols, ',');
  else
    raise exception 'No such kind of history: %', p_kind;
  end if;
  return jsonb_build_object('rows', v_n, 'csv', case when v_n > 0 then v_head || E'\n' || v_csv || E'\n' end);
end $function$;

-- public.history_done2
CREATE OR REPLACE FUNCTION public.history_done2(p_kind text, p_world uuid, p_week integer, p_rows integer, p_bytes integer, p_path text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_n int;
begin
  if p_kind not in ('market', 'conn', 'fares') then raise exception 'No such kind of history: %', p_kind; end if;
  if p_week >= game.week_of((select w.game_day from public.worlds w where w.id = p_world))
               - game.param(case when p_kind = 'fares' then 'history_keep_weeks_fares' else 'history_keep_weeks_pairs' end)::int then
    raise exception 'Week % is not old enough to move', p_week;
  end if;
  if coalesce(p_rows, 0) <= 0 or coalesce(p_bytes, 0) <= 0 or coalesce(p_path, '') = '' then
    raise exception 'A file with rows, a size and a path is needed';
  end if;
  if p_kind = 'market' then
    delete from public.market_week_history h where h.world_id = p_world and h.week = p_week;
  elsif p_kind = 'fares' then   -- 0082
    delete from public.route_week_fares f using public.routes r
     where r.id = f.route_id and r.world_id = p_world and f.week = p_week;
  else
    delete from public.connection_week_history h using public.airlines al
     where al.id = h.airline_id and al.world_id = p_world and h.week = p_week;
  end if;
  get diagnostics v_n = row_count;
  if v_n <> p_rows then
    raise exception 'The file holds % rows and the database % for week %: nothing was removed', p_rows, v_n, p_week;
  end if;
  insert into public.history_files (world_id, week, kind, rows, bytes, path) values (p_world, p_week, p_kind, p_rows, p_bytes, p_path)
  on conflict (world_id, week, kind) do update set rows = excluded.rows, bytes = excluded.bytes, path = excluded.path, moved_at = now();
  return jsonb_build_object('removed', v_n);
end $function$;

-- public.admin_storage
CREATE OR REPLACE FUNCTION public.admin_storage()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform game.require_admin();
  return jsonb_build_object(
    'database_bytes', pg_database_size(current_database()),
    'database_limit_bytes', game.param('plan_db_mb')::bigint * 1024 * 1024,
    'history_bytes', pg_total_relation_size('public.route_week_history'),
    'history_rows', (select count(*) from public.route_week_history),
    'keep_weeks', game.param('history_keep_weeks')::int,
    -- 0076: the city pairs', connections' and world's rows
    'pairs_bytes', pg_total_relation_size('public.market_week_history') + pg_total_relation_size('public.connection_week_history')
                   + pg_total_relation_size('public.world_week_history'),
    'pairs_rows', (select count(*) from public.market_week_history) + (select count(*) from public.connection_week_history)
                  + (select count(*) from public.world_week_history),
    'pairs_keep_weeks', game.param('history_keep_weeks_pairs')::int,
    -- 0082: the fare-by-fare lines
    'fares_bytes', pg_total_relation_size('public.route_week_fares'),
    'fares_rows', (select count(*) from public.route_week_fares),
    'fares_keep_weeks', game.param('history_keep_weeks_fares')::int,
    'files', (select count(*) from public.history_files),
    'files_rows', (select coalesce(sum(f.rows), 0) from public.history_files f),
    'files_bytes', (select coalesce(sum(f.bytes), 0) from public.history_files f),
    'files_limit_bytes', game.param('plan_files_mb')::bigint * 1024 * 1024,
    'last_file_at', (select max(f.moved_at) from public.history_files f),
    'ready_weeks', jsonb_array_length(public.history_next(1000)) + jsonb_array_length(public.history_next2(1000)));
end $function$;

-- public.chair_picture
CREATE OR REPLACE FUNCTION public.chair_picture(p_airline uuid, p_route uuid, p_weeks integer[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.airlines%rowtype; v_k int; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  if not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline) then raise exception 'Not your route'; end if;
  select count(distinct w) into v_k from unnest(p_weeks) w;
  if coalesce(v_k, 0) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  -- by weeks before the flight week, where every chosen week has been on sale that long
  -- 0082: fare is the average fare paid in that week of selling (ticket money over travellers; a connecting traveller
  -- counts with this route's part of the fare), or the fare on sale at its end where nobody booked; money and booked
  -- are its two halves, so that a screen can average over several weeks
  select coalesce(jsonb_agg(jsonb_build_object('n', z.n, 'share', round(z.share::numeric, 4), 'fare', round(z.fare),
                                               'money', round(z.money), 'booked', round(z.booked, 1)) order by z.n desc), '[]'::jsonb)
    into v_out
    from (select h.week - h.sell_week as n,
                 (sum(h.t_be + h.t_l + h.t_u + h.t_b) / nullif(sum(h.seats_e + h.seats_b), 0))::float8 as share,
                 (case when sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8) >= 0.5
                       then sum((h.rev_e + h.rev_b)::float8) / sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8)
                       else avg(case when h.saver_open then h.price_s else h.price_f end) end)::numeric as fare,
                 coalesce(sum((h.rev_e + h.rev_b)::float8), 0)::numeric as money,
                 coalesce(sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8), 0)::numeric as booked
            from public.route_week_history h
           where h.route_id = p_route and h.week = any (p_weeks) and h.week - h.sell_week >= 0
           group by 1 having count(*) = v_k) z;
  return v_out;
end $function$;

-- game.truth_route
CREATE OR REPLACE FUNCTION game.truth_route(p_world uuid, p_a text, p_b text, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype; m public.markets%rowtype; pa public.airports%rowtype; pb public.airports%rowtype;
  g record;
  v_region text; v_now int; v_ref float8; v_lam float8; v_psx float8;
  v_sb float8; v_sl float8; v_su float8; v_grow float8;
  v_fb float8; v_fl float8; v_fu float8; v_events jsonb; v_has_ev boolean; v_th float8;
  v_gb float8; v_gl float8; v_gu float8; v_gems jsonb;
  v_nz float8; v_eb float8; v_el float8; v_eu float8; v_tb float8; v_tl float8; v_tu float8;
  v_ub float8; v_ul float8; v_uu float8; v_pb0 float8; v_pl0 float8; v_pu0 float8; v_pb1 float8; v_pl1 float8; v_pu1 float8;
  v_curve jsonb; v_bands jsonb; v_fares jsonb; v_year jsonb; v_feed jsonb; v_air jsonb;
  v_mf float8; v_fly numeric; v_turn numeric; v_seats numeric; v_days int; v_study jsonb; v_country text;
  v_s0b float8; v_s0l float8; v_s0u float8; v_grow0 float8;
begin
  select * into rw from public.worlds where id = p_world;
  if not found then raise exception 'There is no such world'; end if;
  if p_week is null or p_week < 1 then raise exception 'A flight week is 1 or later'; end if;
  select * into m from public.markets where a = least(upper(p_a), upper(p_b)) and b = greatest(upper(p_a), upper(p_b));
  if not found then raise exception 'There is no market between % and %', p_a, p_b; end if;
  select * into pa from public.airports where iata = m.a;
  select * into pb from public.airports where iata = m.b;
  v_region := game.world_region(p_world);
  v_now := game.week_of(rw.game_day + 1);
  select * into g from jsonb_to_record(game.params_for(p_world)) as x(
    seg_biz_a float8, seg_biz_price float8, seg_biz_freq float8, seg_biz_comfort float8,
    seg_lei_a float8, seg_lei_price float8, seg_lei_freq float8, seg_lei_comfort float8,
    seg_bud_a float8, seg_bud_price float8, seg_bud_freq float8, seg_bud_comfort float8,
    biz_fare_mult float8, nest_lambda float8, growth_year float8, growth_year_intl float8, season_start_month float8,
    demand_noise_sd float8, noshow_biz float8, noshow_lei float8, noshow_bud float8, noshow_market_sd float8,
    conn_stop_biz float8, conn_stop_lei float8, conn_stop_bud float8, conn_detour_biz float8, conn_detour_lei float8,
    conn_detour_bud float8, conn_calc_detour float8, conn_recapture float8, conn_min_leg_km float8);
  -- 0054: a week of selling already played has its own fare level on record; later weeks use today's
  v_ref := m.ref_fare::float8 * coalesce((select ww.fare_index from public.world_weeks ww
                                           where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;
  v_lam := g.nest_lambda;

  -- the week's travellers, exactly as game.rm_setup: season, growth and the world's size, festivals and events
  select s.biz, s.lei, s.bud into v_sb, v_sl, v_su from public.season_factors s
   where s.month = ((g.season_start_month::int - 1 + ((((p_week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1;
  v_grow := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                  ((p_week - 1) * 7 + 3) / 364.0) * rw.demand_scale;
  select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8,
         (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb), count(*) > 0
    into v_fb, v_fl, v_fu, v_events, v_has_ev
    from generate_series(0, 6) dd
    join public.demand_events e
      on (((p_week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not m.intl)
     and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions));
  v_th := least(0.9, case when m.intl then game.param('rm_early_intl') else game.param('rm_early_dom') end::float8
                     + case when v_has_ev then game.param('rm_early_event')::float8 else 0 end);
  -- hidden demand (gems) and the week's swing: what the airlines do not expect
  -- (greatest and least skip a null, so a week with no gem must give 0 before them, not the 300 limit)
  select exp(greatest(-300, least(300, coalesce(sum(ln(x.fb)), 0)))), exp(greatest(-300, least(300, coalesce(sum(ln(x.fl)), 0)))),
         exp(greatest(-300, least(300, coalesce(sum(ln(x.fu)), 0)))),
         coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'factor', round(x.m::numeric, 2)) order by x.kind), '[]'::jsonb)
    into v_gb, v_gl, v_gu, v_gems
    from game.gem_market(p_world, m.a, m.b, p_week, p_week) x;
  v_nz := exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || p_week)
                                        - g.demand_noise_sd ^ 2 / 14)));
  v_eb := 7 * m.n_biz * v_sb * v_fb * v_grow; v_el := 7 * m.n_lei * v_sl * v_fl * v_grow; v_eu := 7 * m.n_bud * v_su * v_fu * v_grow;
  v_tb := v_eb * v_gb * v_nz; v_tl := v_el * v_gl * v_nz; v_tu := v_eu * v_gu * v_nz;

  -- the booking curve: the share who have come to book by each week out (51 weeks out first, departure last), and
  -- the mix of travellers arriving in each stretch of the sale
  select jsonb_build_object(
           'weeks_out', jsonb_agg(c.n order by c.n desc),
           'business', jsonb_agg(round(c.cb::numeric, 4) order by c.n desc),
           'leisure', jsonb_agg(round(c.cl::numeric, 4) order by c.n desc),
           'budget', jsonb_agg(round(c.cu::numeric, 4) order by c.n desc),
           'all', jsonb_agg(round(((c.cb * v_tb + c.cl * v_tl + c.cu * v_tu) / nullif(v_tb + v_tl + v_tu, 0))::numeric, 4) order by c.n desc))
    into v_curve
    from (select t.n, sum(t.b) over w as cb, sum(t.l) over w as cl, sum(t.u) over w as cu
            from game.truth_curve(p_world, v_th) t window w as (order by t.n desc)) c;

  -- one airline alone, two round trips a day, a standard cabin (as public.route_study): P(fly) = e^U / (1 + e^U)
  v_psx := game.market_ps(p_world, m.a, m.b);   -- 0057
  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3) + g.seg_biz_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_ul := g.seg_lei_a + g.seg_lei_freq * ln(3) + g.seg_lei_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_uu := g.seg_bud_a + g.seg_bud_freq * ln(3) + g.seg_bud_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  select jsonb_agg(jsonb_build_object('pct', f.pct, 'fare', round(v_ref * f.pct / 100.0),
           'business', round(v_tb * q.pb), 'leisure', round(v_tl * q.pl), 'budget', round(v_tu * q.pu),
           'all', round(v_tb * q.pb + v_tl * q.pl + v_tu * q.pu)) order by f.pct)
    into v_fares
    from generate_series(50, 200, 10) f(pct)
    cross join lateral (select 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pb,
                               1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pl,
                               1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pu) q;
  v_pb0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price)))));
  v_pl0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price)))));
  v_pu0 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price)))));
  v_pb1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * (1 + 0.1 * v_psx))))));
  v_pl1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * (1 + 0.1 * v_psx))))));
  v_pu1 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * (1 + 0.1 * v_psx))))));
  -- bookings lost to a fare 10% up, by the mix of travellers who book in each stretch of the sale
  select jsonb_agg(jsonb_build_object('weeks_out', b.label,
           'fall_pct', round((100 * (1 - (b.wb * v_pb1 + b.wl * v_pl1 + b.wu * v_pu1) / nullif(b.wb * v_pb0 + b.wl * v_pl0 + b.wu * v_pu0, 0)))::numeric, 1),
           'business_share', round((b.wb / nullif(b.wb + b.wl + b.wu, 0))::numeric, 3)) order by b.band)
    into v_bands
    from (select case when t.n <= 1 then 0 when t.n <= 4 then 1 when t.n <= 12 then 2 else 3 end as band,
                 case when t.n <= 1 then '0 to 1' when t.n <= 4 then '2 to 4' when t.n <= 12 then '5 to 12' else '13 or more' end as label,
                 sum(t.b) * v_tb as wb, sum(t.l) * v_tl as wl, sum(t.u) * v_tu as wu
            from game.truth_curve(p_world, v_th) t group by 1, 2) b;

  -- the coming year, week by week: what airlines expect, and the truth with hidden demand and each week's swing
  select jsonb_agg(jsonb_build_object('week', w.week, 'expected', round(t.e), 'truth', round(t.t),
           'festival', ev.names, 'hidden', gm.week is not null) order by w.week)
    into v_year
    from generate_series(v_now, v_now + game.param('sale_weeks')::int - 1) w(week)
    join public.season_factors s
      on s.month = ((g.season_start_month::int - 1 + ((((w.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1
    cross join lateral (
      select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8 as fb, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8 as fl,
             (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8 as fu, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb) as names
        from generate_series(0, 6) dd
        join public.demand_events e
          on (((w.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
         and e.region = v_region
         and (e.domestic is null or e.domestic = not m.intl)
         and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
         and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))) ev
    left join (select x.week, exp(greatest(-300, least(300, sum(ln(x.fb))))) as fb, exp(greatest(-300, least(300, sum(ln(x.fl))))) as fl,
                      exp(greatest(-300, least(300, sum(ln(x.fu))))) as fu
                 from game.gem_market(p_world, m.a, m.b, v_now, v_now + game.param('sale_weeks')::int - 1) x
                where abs(x.m - 1) > 0.0001 group by x.week) gm on gm.week = w.week
    cross join lateral (
      select 7 * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                       ((w.week - 1) * 7 + 3) / 364.0) * rw.demand_scale as k,
             exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || w.week)
                                           - g.demand_noise_sd ^ 2 / 14))) as nz) f
    cross join lateral (
      select f.k * (m.n_biz * s.biz * ev.fb + m.n_lei * s.lei * ev.fl + m.n_bud * s.bud * ev.fu) as e,
             f.k * f.nz * (m.n_biz * s.biz * ev.fb * coalesce(gm.fb, 1) + m.n_lei * s.lei * ev.fl * coalesce(gm.fl, 1)
                           + m.n_bud * s.bud * ev.fu * coalesce(gm.fu, 1)) as t) t;

  -- the city pairs that could flow over this route: travellers between X and one end who could change at the other
  -- (the engine's limits: each leg conn_min_leg_km or longer, the way round at most conn_calc_detour times direct)
  select coalesce(jsonb_agg(to_jsonb(q) order by q.travellers desc, q.pair), '[]'::jsonb) into v_feed
    from (
      select x.other || ' – ' || x.far as pair, x.via as change_at, least(x.other, x.via) || ' – ' || greatest(x.other, x.via) as other_sector,
             round(x.t) as travellers, round(((x.detour - 1) * 100)::numeric) as detour_pct
        from (
          select h.via, h.far, case when mk.a = h.far then mk.b else mk.a end as other,
                 (7 * (mk.n_biz + mk.n_lei + mk.n_bud) * rw.demand_scale)::float8 as t,
                 (lg.km + m.km)::float8 / nullif(mk.km, 0) as detour, lg.km as leg_km
            from (values (m.a, m.b), (m.b, m.a)) h(via, far)
            join public.markets mk on (mk.a = h.far or mk.b = h.far) and h.via not in (mk.a, mk.b)
            join public.markets lg on lg.a = least(h.via, case when mk.a = h.far then mk.b else mk.a end)
                                  and lg.b = greatest(h.via, case when mk.a = h.far then mk.b else mk.a end)) x
        join public.airports ap on ap.iata = x.other and (ap.home = v_region or v_region = any (ap.seen_in))
       where x.detour <= g.conn_calc_detour and x.leg_km >= g.conn_min_leg_km and m.km >= g.conn_min_leg_km
       order by x.t desc limit 12) q;

  -- what a study would report today, before its own error (public.route_study)
  select sum(d.pax_econ + d.pax_biz), sum(d.spill), sum(d.seats_econ + d.seats_biz), count(distinct d.game_day)
    into v_fly, v_turn, v_seats, v_days
    from public.routes r join public.route_daily d on d.route_id = r.id and d.game_day > rw.game_day - 28
   where r.world_id = p_world and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;
  if coalesce(v_fly, 0) > 0 then
    v_study := jsonb_build_object('flown', true, 'flying_day', round(v_fly / v_days / 2), 'turned_away_day', round(v_turn / v_days / 2),
                                  'load', round(least(1, v_fly / nullif(v_seats, 0)), 3));
  else
    select s.biz, s.lei, s.bud into v_s0b, v_s0l, v_s0u from public.season_factors s
     where s.month = ((g.season_start_month::int - 1 + ((((rw.game_day + 1) - 1) % 364) * 12) / 364) % 12) + 1;
    v_grow0 := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, rw.game_day / 364.0) * rw.demand_scale;
    v_study := jsonb_build_object('flown', false,
      'untapped_day', round(((m.n_biz * v_s0b * v_pb0 + m.n_lei * v_s0l * v_pl0 + m.n_bud * v_s0u * v_pu0) * v_grow0)::numeric));
  end if;
  v_study := v_study || jsonb_build_object(
    'quick_width', game.param('study_quick_width'), 'full_width', game.param('study_full_width'),
    'next_quarter', round(game.season_mix(rw.game_day + 1 + 91, m.n_biz, m.n_lei, m.n_bud) / game.season_mix(rw.game_day + 1, m.n_biz, m.n_lei, m.n_bud)
                          * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, 91 / 364.0)::numeric, 2));

  -- the airlines flying it that week
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', al.code, 'name', al.name, 'computer', al.is_ai,
           'flights', x.trips, 'seats_economy', x.seats_e, 'seats_business', x.seats_b, 'seat_km', round((x.seats_e + x.seats_b) * m.km),
           'booked', jsonb_build_object('business_in_economy', round(x.bk_be), 'leisure', round(x.bk_l), 'budget', round(x.bk_u),
                                        'business_cabin', round(x.bk_b), 'flexi', round(x.bk_f),
                                        'connecting', round(coalesce(x.bk_cx, 0) + coalesce(x.bk_cxb, 0))),
           'fares', jsonb_build_object('saver', x.price_e, 'flexi', x.price_f, 'business', x.price_b, 'saver_open', x.saver_open),
           'seat_value', jsonb_build_object('economy', round(x.bid_e), 'business', round(x.bid_b)),
           'revenue', round(x.rev_e + x.rev_b), 'connecting_revenue', round(coalesce(x.rev_cx, 0)),
           'expected_economy', round(x.exp_e), 'turned_away', round(x.spill),
           'flown', case when x.flown_e is not null then jsonb_build_object(
                      'economy', round(x.flown_e), 'business', round(x.flown_b), 'revenue', round(x.rev_flown_e + x.rev_flown_b),
                      'no_shows', round(x.noshow), 'denied', round(x.denied), 'empty', round(x.spoil)) end,
           'curve', jsonb_build_object('sold', to_jsonb(x.sold_n), 'fare', to_jsonb(x.price_n), 'seat_value', to_jsonb(x.bid_n)),
           'by_hand', (select to_jsonb(wp) - 'route_id' - 'week' - 'set_day' from public.route_week_plans wp
                        where wp.route_id = x.route_id and wp.week = x.week),
           'selling_way', x.strategy,
           -- 0057: what autopilot believes: its forecast against the market's expected travellers, its price estimate
           'autopilot', (select jsonb_build_object('flown_weeks', bl.flown, 'first_guess', bl.prior_src,
                           'forecast_pct', round((100 * (bl.fcm - 1))::numeric, 1), 'route_pct', round((100 * (exp(bl.lvl) - 1))::numeric, 1),
                           'price_estimate', round(bl.psb::numeric, 3), 'price_truth', round(bl.psx::numeric, 3))
                           from game.ap_belief(x.route_id, x.week) bl),
           -- 0056: what the flight week earned of what it could have
           'score', (select jsonb_build_object('earned', round(sc.earned::float8::numeric), 'could', round(sc.could::float8::numeric),
                       'share', round((sc.earned / nullif(sc.could, 0))::float8::numeric, 3), 'spoil', round(sc.spoil::float8::numeric), 'spill', round(sc.spill::float8::numeric),
                       'more_seats', round((sc.could_free - sc.could)::float8::numeric), 'seat_worth', round(sc.seat_e::float8::numeric),
                       'rask', round((sc.earned / nullif(sc.ask, 0))::float8::numeric, 2), 'rask_could', round((sc.could / nullif(sc.ask, 0))::float8::numeric, 2),
                       'carried', round(sc.q_e::float8::numeric), 'could_carry', round(sc.q_could_e::float8::numeric), 'wanted', round(sc.q_free_e::float8::numeric),
                       'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole,
                       'flown_weeks', sc.flown, 'causes', case when sc.c_fc is not null then jsonb_build_object(
                         'forecast', round(sc.c_fc::float8::numeric), 'price_sensitivity', round(sc.c_ps::float8::numeric),
                         'rival_fares', round(sc.c_rv::float8::numeric), 'selling_way', round(sc.c_ot::float8::numeric)) end)
                       from public.route_week_scores sc where sc.route_id = x.route_id and sc.week = x.week),
           -- 0054: the flight week, week of selling by week of selling (nearest first)
           'history', (select coalesce(jsonb_agg(jsonb_build_object(
                         'weeks_out', h.week - h.sell_week,
                         'business', round((h.b_bs + h.b_bf + h.b_cb)::numeric, 1), 'leisure', round((h.b_ls + h.b_lf + h.b_cl)::numeric, 1),
                         'budget', round((h.b_us + h.b_uf + h.b_cu)::numeric, 1), 'business_cabin', round(h.b_bb::numeric, 1),
                         'flexi', round((h.b_bf + h.b_lf + h.b_uf)::numeric, 1), 'connecting', round((h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'saver', h.price_s, 'flexi_fare', h.price_f, 'business_fare', h.price_b, 'saver_open', h.saver_open,
                         'seat_value', round(h.bid_e::numeric), 'rival_low', h.rival_low, 'turned_away', round(h.lost::numeric, 1),
                         'taken', round((h.rev_e + h.rev_b)::float8::numeric), 'still_expected', round((h.fc_b + h.fc_l + h.fc_u)::numeric),
                         'by_hand', h.by_hand,
                         -- 0082: the average fare paid that week, and which fare sold how many seats
                         'booked', round((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'fares', (select jsonb_agg(jsonb_build_object('saver', round(f.fare_s::numeric), 'flexi', round(f.fare_f::numeric),
                                            'business', round(f.fare_b::numeric), 'saver_seats', round(f.n_s::numeric, 1), 'flexi_seats', round(f.n_f::numeric, 1),
                                            'business_seats', round(f.n_b::numeric, 1), 'connecting', round(f.n_cx::numeric, 1),
                                            'money', round((f.money + f.money_cx)::float8::numeric), 'steps', f.steps) order by f.step)
                                     from public.route_week_fares f
                                    where f.route_id = h.route_id and f.week = h.week and f.sell_week = h.sell_week))
                       order by h.sell_week desc), '[]'::jsonb)
                         from public.route_week_history h where h.route_id = x.route_id and h.week = x.week)) order by al.code), '[]'::jsonb)
    into v_air
    from public.route_weeks x
    join public.routes r on r.id = x.route_id
    join public.airlines al on al.id = x.airline_id
   where x.world_id = p_world and x.week = p_week and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;

  v_mf := exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2)));
  v_country := case when pa.home is distinct from v_region then pa.country when pb.home is distinct from v_region then pb.country end;

  return jsonb_build_object(
    'pair', jsonb_build_object('a', m.a, 'b', m.b, 'city_a', pa.city, 'city_b', pb.city, 'km', m.km, 'international', m.intl,
                               'week', p_week, 'week_now', v_now, 'flown', p_week < v_now),
    'travellers', jsonb_build_object(
      'expected', jsonb_build_object('business', round(v_eb), 'leisure', round(v_el), 'budget', round(v_eu), 'all', round(v_eb + v_el + v_eu)),
      'truth', jsonb_build_object('business', round(v_tb), 'leisure', round(v_tl), 'budget', round(v_tu), 'all', round(v_tb + v_tl + v_tu)),
      'share', jsonb_build_object('business', round((v_tb / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'leisure', round((v_tl / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'budget', round((v_tu / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3)),
      'parts', jsonb_build_object(
        'ordinary_week', jsonb_build_object('business', round(7 * m.n_biz * rw.demand_scale), 'leisure', round(7 * m.n_lei * rw.demand_scale),
                                            'budget', round(7 * m.n_bud * rw.demand_scale)),
        'season', jsonb_build_object('business', v_sb, 'leisure', v_sl, 'budget', v_su),
        'growth', round((v_grow / nullif(rw.demand_scale, 0))::numeric, 3),
        'festival', jsonb_build_object('business', round(v_fb::numeric, 3), 'leisure', round(v_fl::numeric, 3), 'budget', round(v_fu::numeric, 3)),
        'hidden', jsonb_build_object('business', round(v_gb::numeric, 3), 'leisure', round(v_gl::numeric, 3), 'budget', round(v_gu::numeric, 3)),
        'swing', round(v_nz::numeric, 3)),
      'festivals', v_events, 'hidden_demand', v_gems),
    'booking_curve', v_curve,
    'fares', jsonb_build_object('reference', round(v_ref), 'business_cabin', round(v_ref * g.biz_fare_mult), 'at_fare', v_fares),
    'sensitivity', jsonb_build_object(
      'market_factor', round(v_psx::numeric, 3),   -- 0057: this market against the region
      'fall_pct', jsonb_build_object('business', round((100 * (1 - v_pb1 / nullif(v_pb0, 0)))::numeric, 1),
                                     'leisure', round((100 * (1 - v_pl1 / nullif(v_pl0, 0)))::numeric, 1),
                                     'budget', round((100 * (1 - v_pu1 / nullif(v_pu0, 0)))::numeric, 1)),
      'by_weeks_out', v_bands,
      'switch_keep_pct', jsonb_build_object(
        'business', round((100 / (1 + exp(greatest(-300, least(300, g.seg_biz_price * v_psx * 0.1 / v_lam)))))::numeric, 1),
        'leisure', round((100 / (1 + exp(greatest(-300, least(300, g.seg_lei_price * v_psx * 0.1 / v_lam)))))::numeric, 1),
        'budget', round((100 / (1 + exp(greatest(-300, least(300, g.seg_bud_price * v_psx * 0.1 / v_lam)))))::numeric, 1))),
    'connections', jsonb_build_object(
      'stop_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_stop_biz)::numeric), 'leisure', round((100 * g.conn_stop_lei)::numeric),
                                             'budget', round((100 * g.conn_stop_bud)::numeric)),
      'detour_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_detour_biz)::numeric), 'leisure', round((100 * g.conn_detour_lei)::numeric),
                                               'budget', round((100 * g.conn_detour_bud)::numeric)),
      'turned_away_try_a_connection', g.conn_recapture > 0, 'could_flow', v_feed),
    'no_shows_pct', jsonb_build_object('business', round((100 * g.noshow_biz * v_mf)::numeric, 1), 'leisure', round((100 * g.noshow_lei * v_mf)::numeric, 1),
                                       'budget', round((100 * g.noshow_bud * v_mf)::numeric, 1)),
    'limits', jsonb_build_object(
      'airports', jsonb_build_array(
        jsonb_build_object('iata', pa.iata, 'runway_class', pa.runway_class, 'slots_a_day', pa.slot_cap),
        jsonb_build_object('iata', pb.iata, 'runway_class', pb.runway_class, 'slots_a_day', pb.slot_cap)),
      'seats_between_countries', case when m.intl and v_country is not null then jsonb_build_object(
        'country', v_country, 'allowed', game.seat_limit(p_world, v_country), 'used', game.seats_used(p_world, v_country)) end),
    'study', v_study,
    'year', v_year,
    'airlines', v_air);
end $function$;

