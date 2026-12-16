# Migration 0082: the fare-by-fare record of a week of selling (spec 14.69).
# Build: python3 -I tools/fnpatch.py tools/patches/0082_fare_steps.py supabase/migrations/0082_fare_steps.sql
# (delete the migration file first: fnpatch reads each function's current definition from the migrations as they stand).

HEAD = r"""-- Migration 0082 (spec 14.69; the owner, 15 Dec 2026, 12:59 IST: "can we not have dynamic pricing for each seat while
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

"""

PATCHES = [
    ('game.rm_sell', [
        ("""  -- connections (as the first engine's network selling): each a pair of the airline's routes through one airport
""",
         """  -- 0082: the fare-by-fare record of this week of selling: each step's fares and running sums (game.rm_fares_note),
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
"""),
        ("""  perform game.rm_connect_note(true);   -- 0077: the week's running count of each connection (written at the week's end)
  perform game.rm_book();
""",
         """  perform game.rm_connect_note(true);   -- 0077: the week's running count of each connection (written at the week's end)
  perform game.rm_book();
  perform game.rm_fares_note(0);   -- 0082: what this step sold, and at which fares
"""),
        ("""    perform game.rm_connect_note(false);
    perform game.rm_book();
""",
         """    perform game.rm_connect_note(false);
    perform game.rm_book();
    perform game.rm_fares_note(t);   -- 0082
"""),
        ("""  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
""",
         """  perform game.rm_fares_write(p_world, v_w);   -- 0082: which fare sold how many seats, kept
  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
"""),
    ]),
    ('public.admin_books', [
        ("""  lines_(ord, key, say, l, r) as (""",
         """  -- 0082: the fare-by-fare lines of the same week of selling (none for a week sold before 0082: its two lines are left out)
  fr as (
    select coalesce(sum(f.n_s + f.n_f + f.n_b + f.n_cx), 0)::float8 as seats,
           coalesce(sum((coalesce(f.fare_s, 0)::float8 * f.n_s + f.fare_f::float8 * f.n_f + coalesce(f.fare_b, 0)::float8 * f.n_b) * f.fxm + f.money_cx), 0)::float8 as rev,
           count(*) as n
      from public.route_week_fares f join public.routes r on r.id = f.route_id
     where r.world_id = p_world and f.sell_week = v_s),
  lines_(ord, key, say, l, r) as ("""),
        ("""                     mk.look + mk.extra, mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away from mk)""",
         """                     mk.look + mk.extra, mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away from mk
    union all select 7, 'fare_seats', 'Seats sold, fare by fare, against the routes'' bookings', fr.seats, rt.ns + rt.cx from fr, rt where fr.n > 0
    union all select 8, 'fare_money', 'Each fare times its seats against the ticket money', fr.rev, rt.rev from fr, rt where fr.n > 0)"""),
    ]),
    ('public.history_next2', [
        ("""                   where w.status <> 'setup'
                   group by w.id, h.week) y""",
         """                   where w.status <> 'setup'
                   group by w.id, h.week
                  union all   -- 0082: the fare-by-fare lines
                  select 'fares', w.id, f.week, count(*)
                    from public.worlds w
                    join public.routes r on r.world_id = w.id
                    join public.route_week_fares f on f.route_id = r.id and f.week < game.week_of(w.game_day) - game.param('history_keep_weeks_fares')::int
                   where w.status <> 'setup'
                   group by w.id, f.week) y"""),
    ]),
    ('public.history_take2', [
        ("""  else
    raise exception 'No such kind of history: %', p_kind;""",
         """  elsif p_kind = 'fares' then   -- 0082
    select array_agg(a.attname::text order by a.attnum), array_agg(a.atttypid = 'real'::regtype order by a.attnum) into v_cols, v_real
      from pg_attribute a where a.attrelid = 'public.route_week_fares'::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'route_id';
    select count(*), string_agg(al.code || ',' || r.origin || ',' || r.dest || ',' || game.history_line(to_jsonb(f), v_cols, v_real), E'\\n'
                                order by al.code, r.origin, r.dest, f.sell_week, f.step) into v_n, v_csv
      from public.route_week_fares f join public.routes r on r.id = f.route_id join public.airlines al on al.id = r.airline_id
     where r.world_id = p_world and f.week = p_week;
    v_head := 'airline,origin,dest,' || array_to_string(v_cols, ',');
  else
    raise exception 'No such kind of history: %', p_kind;"""),
    ]),
    ('public.history_done2', [
        ("""  if p_kind not in ('market', 'conn') then raise exception 'No such kind of history: %', p_kind; end if;
  if p_week >= game.week_of((select w.game_day from public.worlds w where w.id = p_world)) - game.param('history_keep_weeks_pairs')::int then""",
         """  if p_kind not in ('market', 'conn', 'fares') then raise exception 'No such kind of history: %', p_kind; end if;
  if p_week >= game.week_of((select w.game_day from public.worlds w where w.id = p_world))
               - game.param(case when p_kind = 'fares' then 'history_keep_weeks_fares' else 'history_keep_weeks_pairs' end)::int then"""),
        ("""  if p_kind = 'market' then
    delete from public.market_week_history h where h.world_id = p_world and h.week = p_week;
  else""",
         """  if p_kind = 'market' then
    delete from public.market_week_history h where h.world_id = p_world and h.week = p_week;
  elsif p_kind = 'fares' then   -- 0082
    delete from public.route_week_fares f using public.routes r
     where r.id = f.route_id and r.world_id = p_world and f.week = p_week;
  else"""),
    ]),
    ('public.admin_storage', [
        ("""    'pairs_keep_weeks', game.param('history_keep_weeks_pairs')::int,""",
         """    'pairs_keep_weeks', game.param('history_keep_weeks_pairs')::int,
    -- 0082: the fare-by-fare lines
    'fares_bytes', pg_total_relation_size('public.route_week_fares'),
    'fares_rows', (select count(*) from public.route_week_fares),
    'fares_keep_weeks', game.param('history_keep_weeks_fares')::int,"""),
    ]),
    ('public.chair_picture', [
        ("""  select coalesce(jsonb_agg(jsonb_build_object('n', z.n, 'share', round(z.share::numeric, 4), 'fare', round(z.fare)) order by z.n desc), '[]'::jsonb)""",
         """  -- 0082: fare is the average fare paid in that week of selling (ticket money over travellers; a connecting traveller
  -- counts with this route's part of the fare), or the fare on sale at its end where nobody booked; money and booked
  -- are its two halves, so that a screen can average over several weeks
  select coalesce(jsonb_agg(jsonb_build_object('n', z.n, 'share', round(z.share::numeric, 4), 'fare', round(z.fare),
                                               'money', round(z.money), 'booked', round(z.booked, 1)) order by z.n desc), '[]'::jsonb)"""),
        ("""                 avg(case when h.saver_open then h.price_s else h.price_f end)::numeric as fare""",
         """                 (case when sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8) >= 0.5
                       then sum((h.rev_e + h.rev_b)::float8) / sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8)
                       else avg(case when h.saver_open then h.price_s else h.price_f end) end)::numeric as fare,
                 coalesce(sum((h.rev_e + h.rev_b)::float8), 0)::numeric as money,
                 coalesce(sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8), 0)::numeric as booked"""),
    ]),
    ('game.truth_route', [
        ("""                         'by_hand', h.by_hand) order by h.sell_week desc), '[]'::jsonb)""",
         """                         'by_hand', h.by_hand,
                         -- 0082: the average fare paid that week, and which fare sold how many seats
                         'booked', round((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'fares', (select jsonb_agg(jsonb_build_object('saver', round(f.fare_s::numeric), 'flexi', round(f.fare_f::numeric),
                                            'business', round(f.fare_b::numeric), 'saver_seats', round(f.n_s::numeric, 1), 'flexi_seats', round(f.n_f::numeric, 1),
                                            'business_seats', round(f.n_b::numeric, 1), 'connecting', round(f.n_cx::numeric, 1),
                                            'money', round((f.money + f.money_cx)::float8::numeric), 'steps', f.steps) order by f.step)
                                     from public.route_week_fares f
                                    where f.route_id = h.route_id and f.week = h.week and f.sell_week = h.sell_week))
                       order by h.sell_week desc), '[]'::jsonb)"""),
    ]),
]

TAIL = r"""
"""
