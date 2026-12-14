-- Migration 0076 (spec 14.65; the owner, 14 Dec 2026, 18:47 IST: "Add it. Very important. Not just for booking curve
-- but to compare it later and check what goes right and wrong in a world. Also keep this one for overall world as
-- well" and "store it as well [...] This helps in reconciliation and testing the fairness of the game"):
-- WEEK-BY-WEEK SALES AT THREE MORE LEVELS. No game rule changes: nothing here is read by the engine.
--   Kept already (0054): route_week_history, a row per route, flight week and week of selling.
--   New, each a row per flight week and week of selling:
--     connection_week_history  a connection (airline, city pair, airport changed at): who chose it, who it had seats
--                              for, its fare and the pair's own, the money to each of its two routes
--     market_week_history      a city pair: everyone who looked that week and what became of them (booked a nonstop,
--                              booked a connection, took an airline outside the world, did not book, found no seat)
--     world_week_history       the whole world: the city pairs added up
--   The city pair's count is made by the engine's booking step itself, apart from the routes' own rows, so the levels
--   can be checked against each other: public.admin_books (the Admin screen's "Do the books add up?").
--   Old rows move to files like the routes' (history_next2, history_take2, history_done2; the edge function `archive`
--   version 2), after history_keep_weeks_pairs weeks; the world's rows are few and stay.
--   Recording must never stop a world: every statement that records is fenced, and a failure is a warning in the log.

insert into public.game_params (key, num, note) values
('history_keep_weeks_pairs', 13, 'weeks after it flies that a flight week''s city-pair and connection rows stay in the database; older ones move to a file (0076)');

-- ---------- a connection, week of selling by week of selling ----------
-- One way, as route_weeks. Small types on purpose: this table grows.
create table public.connection_week_history (
  airline_id uuid not null references public.airlines (id) on delete cascade,
  a text not null, b text not null,      -- the city pair travelled, a before b
  hub text not null,                     -- the airport changed at
  week int not null,                     -- the flight week
  sell_week int not null,                -- the week of selling this row records; weeks out = week - sell_week
  ask_b real not null, ask_l real not null, ask_u real not null,   -- travellers who chose it this week: business, leisure, budget
  bk_b real not null, bk_l real not null, bk_u real not null,      -- those it had seats for on both flights
  rev1 real not null, rev2 real not null,                          -- the money as the route to a and the route to b take it
  fare int not null,                     -- its fare this week, both flights together
  pair_fare int not null,                -- the city pair's own fare it was set under (0071)
  primary key (airline_id, a, b, hub, week, sell_week));
create index connection_week_history_sell_week on public.connection_week_history using brin (sell_week);
alter table public.connection_week_history enable row level security;
revoke all on public.connection_week_history from anon, authenticated;
grant select on public.connection_week_history to authenticated;
create policy read_own on public.connection_week_history for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));
create policy read_admin on public.connection_week_history for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- a city pair, week of selling by week of selling ----------
-- The pair's truth, so admins only (a player learns a market by flying or studying it). One way.
--   look  travellers who looked for a seat on the pair this week (the week's share of the flight week's travellers)
--   ns    booked a nonstop (either cabin)         cx    booked a connection
--   out   took an airline outside the world       none  booked nothing (no offer was worth its fare to them)
--   away  chose an airline of this world and found no seat, there or anywhere else
--   extra travellers the engine counts on top of those who looked: a connection sells its whole week on the week's
--         first day, and inside rm_near_weeks the nonstops sell day by day without taking those travellers off
--   look + extra = ns + cx + out + none + away, type by type
create table public.market_week_history (
  world_id uuid not null references public.worlds (id) on delete cascade,
  a text not null, b text not null,
  week int not null,
  sell_week int not null,
  look_b real not null, look_l real not null, look_u real not null,
  ns_b real not null, ns_l real not null, ns_u real not null,
  cx_b real not null, cx_l real not null, cx_u real not null,
  out_b real not null, out_l real not null, out_u real not null,
  none_b real not null, none_l real not null, none_u real not null,
  away_b real not null, away_l real not null, away_u real not null,
  extra_b real not null, extra_l real not null, extra_u real not null,
  routes smallint not null,              -- nonstop routes on sale for the flight week
  seats real not null,                   -- their seats, both cabins
  fare_low int,                          -- the cheapest nonstop economy fare on sale at the week's end, with seats left
  rev_ns real not null,                  -- ticket money taken this week by the pair's nonstops (connecting travellers' apart),
  rev_cx real not null,                  -- and by connections over the pair
  primary key (world_id, a, b, week, sell_week));
create index market_week_history_sell_week on public.market_week_history using brin (sell_week);
alter table public.market_week_history enable row level security;
revoke all on public.market_week_history from anon, authenticated;
grant select on public.market_week_history to authenticated;
create policy read_admin on public.market_week_history for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- the whole world, week of selling by week of selling ----------
create table public.world_week_history (
  world_id uuid not null references public.worlds (id) on delete cascade,
  week int not null,
  sell_week int not null,
  look_b real not null, look_l real not null, look_u real not null,
  ns_b real not null, ns_l real not null, ns_u real not null,
  cx_b real not null, cx_l real not null, cx_u real not null,
  out_b real not null, out_l real not null, out_u real not null,
  none_b real not null, none_l real not null, none_u real not null,
  away_b real not null, away_l real not null, away_u real not null,
  extra_b real not null, extra_l real not null, extra_u real not null,
  pairs int not null,                    -- city pairs on sale (nonstop or by connection only)
  routes int not null,
  seats real not null,
  rev_ns real not null,
  rev_cx real not null,
  primary key (world_id, week, sell_week));
alter table public.world_week_history enable row level security;
revoke all on public.world_week_history from anon, authenticated;
grant select on public.world_week_history to authenticated;
create policy read_admin on public.world_week_history for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- the last step of a week of selling: the city pairs' rows and the world's ----------
-- Reads pg_temp._mh (the pairs' own count, made by game.rm_sell and filled by game.rm_book) and pg_temp._r2 as the
-- engine left them. A row that is already there is left alone; a failure is a warning, never a stopped world.
create or replace function game.rm_levels(p_world uuid, p_day int) returns void
language plpgsql set search_path = '' set jit = off as $$
declare v_w int := game.week_of(p_day);
begin
  if to_regclass('pg_temp._mh') is null then return; end if;
  begin
    drop table if exists pg_temp._mz;
    create temp table _mz on commit drop as
    select r.a, r.b, r.week, count(*)::int as routes, sum(r.se + r.sb) as seats,
           min(case when r.sopen then r.ps else r.pf end) filter (where r.re > 0.5) as fare_low,
           sum((r.rev_e - r.rev_cx + r.rev_b) * r.fxm) as rev
      from pg_temp._r2 r group by r.a, r.b, r.week;
    insert into public.market_week_history (world_id, a, b, week, sell_week, look_b, look_l, look_u, ns_b, ns_l, ns_u,
      cx_b, cx_l, cx_u, out_b, out_l, out_u, none_b, none_l, none_u, away_b, away_l, away_u, extra_b, extra_l, extra_u,
      routes, seats, fare_low, rev_ns, rev_cx)
    select p_world, h.a, h.b, h.week, v_w, h.look_b, h.look_l, h.look_u, h.ns_b, h.ns_l, h.ns_u,
           h.cx_b, h.cx_l, h.cx_u, h.out_b, h.out_l, h.out_u, h.none_b, h.none_l, h.none_u, h.away_b, h.away_l, h.away_u,
           h.extra_b, h.extra_l, h.extra_u,
           coalesce(z.routes, 0), coalesce(z.seats, 0), round(z.fare_low)::int, coalesce(z.rev, 0), h.rev_cx
      from pg_temp._mh h left join pg_temp._mz z on z.a = h.a and z.b = h.b and z.week = h.week
    on conflict (world_id, a, b, week, sell_week) do nothing;
    insert into public.world_week_history (world_id, week, sell_week, look_b, look_l, look_u, ns_b, ns_l, ns_u,
      cx_b, cx_l, cx_u, out_b, out_l, out_u, none_b, none_l, none_u, away_b, away_l, away_u, extra_b, extra_l, extra_u,
      pairs, routes, seats, rev_ns, rev_cx)
    select p_world, h.week, v_w, sum(h.look_b), sum(h.look_l), sum(h.look_u), sum(h.ns_b), sum(h.ns_l), sum(h.ns_u),
           sum(h.cx_b), sum(h.cx_l), sum(h.cx_u), sum(h.out_b), sum(h.out_l), sum(h.out_u),
           sum(h.none_b), sum(h.none_l), sum(h.none_u), sum(h.away_b), sum(h.away_l), sum(h.away_u),
           sum(h.extra_b), sum(h.extra_l), sum(h.extra_u),
           count(*)::int, coalesce(sum(z.routes), 0)::int, coalesce(sum(z.seats), 0), coalesce(sum(z.rev), 0), sum(h.rev_cx)
      from pg_temp._mh h left join pg_temp._mz z on z.a = h.a and z.b = h.b and z.week = h.week
     group by h.week
    on conflict (world_id, week, sell_week) do nothing;
  exception when others then
    raise warning 'sales history (city pairs, world) not written for week %: %', v_w, sqlerrm;
  end;
  drop table if exists pg_temp._mh;
  drop table if exists pg_temp._mz;
end $$;
revoke all on function game.rm_levels(uuid, int) from public, anon, authenticated;

-- ---------- do the books add up? ----------
-- One week of selling in one world, the levels against each other. Game admins only, read only.
create or replace function public.admin_books(p_world uuid, p_sell_week int default null) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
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
  lines_(ord, key, say, l, r) as (
    select 1, 'nonstop', 'Booked a nonstop: routes against city pairs', rt.ns, mk.ns from rt, mk
    union all select 2, 'connect_routes', 'Connecting travellers: journeys, two flights each, against routes', 2 * jn.bk, rt.cx from jn, rt
    union all select 3, 'connect_pairs', 'Connecting travellers: journeys against city pairs', jn.bk, mk.cx from jn, mk
    union all select 4, 'money', 'Ticket money: routes against city pairs', rt.rev, mk.rev from rt, mk
    union all select 5, 'world', 'City pairs against the world''s total', mk.look + mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away, wd.tot from mk, wd
    union all select 6, 'everyone', 'Everyone who looked: booked, flew with someone else, stayed home or found no seat',
                     mk.look + mk.extra, mk.ns + mk.cx + mk.out_ + mk.none_ + mk.away from mk)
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
end $$;
revoke all on function public.admin_books(uuid, int) from public, anon;
grant execute on function public.admin_books(uuid, int) to authenticated, service_role;

-- ---------- old rows move to files, like the routes' ----------
alter table public.history_files add column kind text not null default 'route';   -- route, market or conn
alter table public.history_files drop constraint history_files_pkey;
alter table public.history_files add primary key (world_id, week, kind);

-- a line of a file: the row's columns in order, reals to five places
create or replace function game.history_line(p_j jsonb, p_cols text[], p_real boolean[]) returns text
language sql immutable set search_path to '' as $$
  select string_agg(coalesce(case when c.is_real then trim_scale(round((p_j ->> c.col)::numeric, 5))::text else p_j ->> c.col end, ''), ',' order by c.ord)
    from unnest(p_cols, p_real) with ordinality c(col, is_real, ord)
$$;
revoke all on function game.history_line(jsonb, text[], boolean[]) from public, anon, authenticated;

-- the oldest flight weeks of city-pair and connection rows past their time in the database
create or replace function public.history_next2(p_limit int default null) returns jsonb
language sql stable security definer set search_path to '' as $$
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
                   group by w.id, h.week) y
           order by y.week, y.world_id, y.kind
           limit greatest(1, coalesce(p_limit, game.param('history_batch')::int))) x;
$$;

-- one world's rows of one kind for one flight week, as text
create or replace function public.history_take2(p_kind text, p_world uuid, p_week int) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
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
  else
    raise exception 'No such kind of history: %', p_kind;
  end if;
  return jsonb_build_object('rows', v_n, 'csv', case when v_n > 0 then v_head || E'\n' || v_csv || E'\n' end);
end $$;

-- the file is stored whole: remove exactly those rows and record it
create or replace function public.history_done2(p_kind text, p_world uuid, p_week int, p_rows int, p_bytes int, p_path text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_n int;
begin
  if p_kind not in ('market', 'conn') then raise exception 'No such kind of history: %', p_kind; end if;
  if p_week >= game.week_of((select w.game_day from public.worlds w where w.id = p_world)) - game.param('history_keep_weeks_pairs')::int then
    raise exception 'Week % is not old enough to move', p_week;
  end if;
  if coalesce(p_rows, 0) <= 0 or coalesce(p_bytes, 0) <= 0 or coalesce(p_path, '') = '' then
    raise exception 'A file with rows, a size and a path is needed';
  end if;
  if p_kind = 'market' then
    delete from public.market_week_history h where h.world_id = p_world and h.week = p_week;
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
end $$;
revoke all on function public.history_next2(int), public.history_take2(text, uuid, int), public.history_done2(text, uuid, int, int, int, text) from public, anon, authenticated;
grant execute on function public.history_next2(int), public.history_take2(text, uuid, int), public.history_done2(text, uuid, int, int, int, text) to service_role;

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
  perform game.rm_levels(p_world, p_day);    -- 0076: the week's row for every city pair and for the world
end $function$;

-- game.rm_book
CREATE OR REPLACE FUNCTION game.rm_book()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare g record;
begin
  select * into g from pg_temp._g;
  drop table if exists pg_temp._d2;
  create temp table _d2 on commit drop as
  with d as (
    select r.route_id, r.week, r.a, r.b, r.re as rme, r.rb as rmb, r.xbs, r.xbf, r.xbb, r.xls, r.xlf, r.xus, r.xuf,
           q.ab * r.dw / 7 * game.sell_k(q.sbt, g.nest_lambda) as kb, q.al * r.dw / 7 * game.sell_k(q.slt, g.nest_lambda) as kl,
           q.au * r.dw / 7 * game.sell_k(q.sut, g.nest_lambda) as ku
      from pg_temp._r2 r join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week),
  e as (
    select d.*, d.kb * d.xbs as dbs, d.kb * d.xbf as dbf, d.kb * d.xbb as dbb, d.kl * d.xls as dls, d.kl * d.xlf as dlf,
           d.ku * d.xus as dus, d.ku * d.xuf as duf from d),
  f as (
    select e.*, least(e.dbb, e.rmb) as gbb, g.biz_downgrade_share * greatest(0, e.dbb - e.rmb) as dg from e)
  select f.*, x.fe,
         (f.dbb - f.gbb - f.dg) + (f.dbs + f.dbf + f.dg) * (1 - x.fe) as lb, (f.dls + f.dlf) * (1 - x.fe) as ll, (f.dus + f.duf) * (1 - x.fe) as lu,
         greatest(0, f.rme - x.tot * x.fe) as le, greatest(0, f.rmb - f.gbb) as lbz
    from f cross join lateral (select f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf as tot,
                                      case when f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf > f.rme
                                           then f.rme / (f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf) else 1 end as fe) x;
  -- recapture: each market's turned-away travellers choose again among what still has seats (and the outside airlines)
  drop table if exists pg_temp._d3;
  create temp table _d3 on commit drop as
  with lost as (
    select a, b, week, sum(lb) as lb, sum(ll) as ll, sum(lu) as lu from pg_temp._d2 group by a, b, week having sum(lb + ll + lu) > 1e-6),
  att as (
    select d.a, d.b, d.week,
           sum(case when d.le > 0.5 then d.xbs + d.xbf else 0 end + case when d.lbz > 0.5 then d.xbb else 0 end) as sb,
           sum(case when d.le > 0.5 then d.xls + d.xlf else 0 end) as sl, sum(case when d.le > 0.5 then d.xus + d.xuf else 0 end) as su
      from pg_temp._d2 d group by d.a, d.b, d.week),
  kk as (
    select l.a, l.b, l.week, l.lb * game.sell_k(s.sb + q.ob_, g.nest_lambda) as kb, l.ll * game.sell_k(s.sl + q.ol, g.nest_lambda) as kl,
           l.lu * game.sell_k(s.su + q.ou, g.nest_lambda) as ku
      from lost l join att s on s.a = l.a and s.b = l.b and s.week = l.week
      join pg_temp._m2 q on q.a = l.a and q.b = l.b and q.week = l.week),
  r as (
    select d.route_id, d.week, d.le,
           case when d.le > 0.5 then k.kb * d.xbs else 0 end as rbs, case when d.le > 0.5 then k.kb * d.xbf else 0 end as rbf,
           case when d.lbz > 0.5 then least(d.lbz, k.kb * d.xbb) else 0 end as rbb,
           case when d.le > 0.5 then k.kl * d.xls else 0 end as rls, case when d.le > 0.5 then k.kl * d.xlf else 0 end as rlf,
           case when d.le > 0.5 then k.ku * d.xus else 0 end as rus, case when d.le > 0.5 then k.ku * d.xuf else 0 end as ruf
      from pg_temp._d2 d join kk k on k.a = d.a and k.b = d.b and k.week = d.week)
  select r.*, case when r.rbs + r.rbf + r.rls + r.rlf + r.rus + r.ruf > r.le then r.le / (r.rbs + r.rbf + r.rls + r.rlf + r.rus + r.ruf) else 1 end as fr
    from r;
  update pg_temp._r2 r set
    g_bs = r.g_bs + n.bs, g_bf = r.g_bf + n.bf, g_bb = r.g_bb + n.bb, g_ls = r.g_ls + n.ls, g_lf = r.g_lf + n.lf,
    g_us = r.g_us + n.us, g_uf = r.g_uf + n.uf,
    rev_e = r.rev_e + (n.bs + n.ls + n.us) * r.ps + (n.bf + n.lf + n.uf) * r.pf,
    rev_f = r.rev_f + (n.bf + n.lf + n.uf) * r.pf, rev_b = r.rev_b + n.bb * r.pb,
    lost = r.lost + n.lost,
    re = greatest(0, r.re - (n.bs + n.bf + n.ls + n.lf + n.us + n.uf)), rb = greatest(0, r.rb - n.bb)
    from (select d.route_id, d.week,
                 d.dbs * d.fe + coalesce(x.rbs * x.fr, 0) as bs, (d.dbf + d.dg) * d.fe + coalesce(x.rbf * x.fr, 0) as bf,
                 d.gbb + coalesce(x.rbb, 0) as bb, d.dls * d.fe + coalesce(x.rls * x.fr, 0) as ls, d.dlf * d.fe + coalesce(x.rlf * x.fr, 0) as lf,
                 d.dus * d.fe + coalesce(x.rus * x.fr, 0) as us, d.duf * d.fe + coalesce(x.ruf * x.fr, 0) as uf,
                 d.lb + d.ll + d.lu as lost
            from pg_temp._d2 d left join pg_temp._d3 x on x.route_id = d.route_id and x.week = d.week) n
   where n.route_id = r.route_id and n.week = r.week;
  -- 0076: the city pair's own count of this step, for the books. Only inside a real week of selling: game.rm_sell
  -- makes pg_temp._mh, a quote has none. It is worked out from this step's demand, apart from the routes' own rows,
  -- so the two can be checked against each other. Read by nothing in the engine, and fenced.
  if to_regclass('pg_temp._mh') is not null then
    begin
      update pg_temp._mh h set
        ns_b = h.ns_b + s.nb, ns_l = h.ns_l + s.nl, ns_u = h.ns_u + s.nu,
        out_b = h.out_b + s.kb * q.ob_ + v.ob, out_l = h.out_l + s.kl * q.ol + v.ol, out_u = h.out_u + s.ku * q.ou + v.ou,
        none_b = h.none_b + q.ab * s.dw / 7 - s.kb * q.sbt, none_l = h.none_l + q.al * s.dw / 7 - s.kl * q.slt,
        none_u = h.none_u + q.au * s.dw / 7 - s.ku * q.sut,
        away_b = h.away_b + s.tb - s.rb - v.ob, away_l = h.away_l + s.tl - s.rl - v.ol, away_u = h.away_u + s.tu - s.ru - v.ou
        from (select d.a, d.b, d.week, max(r.dw) as dw, max(d.kb) as kb, max(d.kl) as kl, max(d.ku) as ku,
                     -- booked: the first choice, and those turned away who chose again
                     sum((d.dbs + d.dbf + d.dg) * d.fe + d.gbb + coalesce((x.rbs + x.rbf) * x.fr + x.rbb, 0)) as nb,
                     sum((d.dls + d.dlf) * d.fe + coalesce((x.rls + x.rlf) * x.fr, 0)) as nl,
                     sum((d.dus + d.duf) * d.fe + coalesce((x.rus + x.ruf) * x.fr, 0)) as nu,
                     -- turned away at the first choice, and how many of them found a seat at the second
                     sum(d.lb) as tb, sum(d.ll) as tl, sum(d.lu) as tu,
                     sum(coalesce((x.rbs + x.rbf) * x.fr + x.rbb, 0)) as rb, sum(coalesce((x.rls + x.rlf) * x.fr, 0)) as rl,
                     sum(coalesce((x.rus + x.ruf) * x.fr, 0)) as ru,
                     -- what still had seats when they chose again
                     sum(case when d.le > 0.5 then d.xbs + d.xbf else 0 end + case when d.lbz > 0.5 then d.xbb else 0 end) as sb,
                     sum(case when d.le > 0.5 then d.xls + d.xlf else 0 end) as sl, sum(case when d.le > 0.5 then d.xus + d.xuf else 0 end) as su
                from pg_temp._d2 d
                join pg_temp._r2 r on r.route_id = d.route_id and r.week = d.week
                left join pg_temp._d3 x on x.route_id = d.route_id and x.week = d.week
               group by d.a, d.b, d.week) s
        join pg_temp._m2 q on q.a = s.a and q.b = s.b and q.week = s.week
        cross join lateral (select   -- those turned away who then took an airline outside the world
            case when s.tb + s.tl + s.tu > 1e-6 then s.tb * game.sell_k(s.sb + q.ob_, g.nest_lambda) * q.ob_ else 0 end as ob,
            case when s.tb + s.tl + s.tu > 1e-6 then s.tl * game.sell_k(s.sl + q.ol, g.nest_lambda) * q.ol else 0 end as ol,
            case when s.tb + s.tl + s.tu > 1e-6 then s.tu * game.sell_k(s.su + q.ou, g.nest_lambda) * q.ou else 0 end as ou) v
       where s.a = h.a and s.b = h.b and s.week = h.week;
    exception when others then
      raise warning 'sales history (city pairs) step not counted: %', sqlerrm;
    end;
  end if;
end $function$;

-- public.history_done
CREATE OR REPLACE FUNCTION public.history_done(p_world uuid, p_week integer, p_rows integer, p_bytes integer, p_path text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_n int;
begin
  if p_week >= game.week_of((select w.game_day from public.worlds w where w.id = p_world)) - game.param('history_keep_weeks')::int then
    raise exception 'Week % is not old enough to move', p_week;
  end if;
  if coalesce(p_rows, 0) <= 0 or coalesce(p_bytes, 0) <= 0 or coalesce(p_path, '') = '' then
    raise exception 'A file with rows, a size and a path is needed';
  end if;
  delete from public.route_week_history h using public.routes r
   where r.id = h.route_id and r.world_id = p_world and h.week = p_week;
  get diagnostics v_n = row_count;
  if v_n <> p_rows then
    raise exception 'The file holds % rows and the database % for week %: nothing was removed', p_rows, v_n, p_week;
  end if;
  insert into public.history_files (world_id, week, rows, bytes, path) values (p_world, p_week, p_rows, p_bytes, p_path)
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
    'files', (select count(*) from public.history_files),
    'files_rows', (select coalesce(sum(f.rows), 0) from public.history_files f),
    'files_bytes', (select coalesce(sum(f.bytes), 0) from public.history_files f),
    'files_limit_bytes', game.param('plan_files_mb')::bigint * 1024 * 1024,
    'last_file_at', (select max(f.moved_at) from public.history_files f),
    'ready_weeks', jsonb_array_length(public.history_next(1000)) + jsonb_array_length(public.history_next2(1000)));
end $function$;

-- nothing a player may run was added without its place in the register, and the consultant's list is whole
do $$ begin
  if exists (select 1 from game.register_gaps()) then
    raise exception 'A player''s function has no row in the register: %', (select string_agg(fn, ', ') from game.register_gaps()); end if;
  if exists (select 1 from game.lookup_gaps()) then
    raise exception 'The consultant''s list has a gap: %', (select string_agg(x::text, ', ') from game.lookup_gaps() x); end if;
end $$;
