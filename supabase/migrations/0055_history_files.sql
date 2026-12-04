-- Migration 0055 (spec 14.43; the pricing rebuild of section 21, stage 1): old week-by-week detail moves to files, so
-- the database stays small. Nothing changes for players, and no game rule reads the rows that move.
--
-- 1. A flight week's rows in route_week_history stay in the database for history_keep_weeks (52, a game year) after it
--    flies. After that they are copied to one compressed file per world and flight week in file storage (bucket
--    'history', private) and only then removed from the database. route_weeks (one row per flight week, with its totals
--    and results) is never touched: it stays for good.
-- 2. The copying is done by the edge function 'archive' (supabase/functions/archive), because only an edge function can
--    write to file storage. It asks the database what is ready (history_next), takes a flight week's rows as text
--    (history_take), stores the file, checks it arrived whole, and then tells the database (history_done), which
--    removes exactly those rows and records the file in history_files. If any step fails nothing is removed and the next
--    call starts again. The three functions answer the service role only.
-- 3. The scheduler calls the edge function once an hour (game.history_call, from game.tick) through pg_net, where pg_net
--    is there (not in the local test database).
-- 4. public.admin_storage(): the database's size, the rows kept week by week and the files written, for the Admin screen.

insert into public.game_params (key, num, note) values
('history_keep_weeks', 52, 'weeks after it flies that a flight week''s week-by-week rows stay in the database; older ones move to a file'),
('history_batch', 6, 'flight weeks the archive moves to files in one call'),
('plan_db_mb', 500, 'the database''s size limit on the current Supabase plan, in MB (shown on the Admin screen)'),
('plan_files_mb', 1024, 'the file storage limit on the current Supabase plan, in MB (shown on the Admin screen)')
on conflict (key) do nothing;

-- text settings (game_params holds numbers only); private to the server
create table if not exists game.settings (
  key   text primary key,
  value text not null,
  note  text not null default ''
);
-- the project's own address, as in app/.env.production: public by design
insert into game.settings (key, value, note) values
('functions_url', 'https://ptdqbzwxvhkrwoneqptr.supabase.co/functions/v1', 'where the scheduler finds the edge functions (empty: it calls none)')
on conflict (key) do nothing;

do $$ begin   -- the scheduler's way to call an edge function; skipped where it is not offered (the local test database)
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
end $$;

-- ---------- the files written ----------
create table public.history_files (
  world_id uuid not null references public.worlds on delete cascade,
  week     int not null,                 -- the flight week
  rows     int not null,
  bytes    int not null,                 -- the file's size, compressed
  path     text not null,                -- inside the bucket 'history'
  moved_at timestamptz not null default now(),
  primary key (world_id, week)
);
alter table public.history_files enable row level security;
revoke all on public.history_files from anon, authenticated;
grant select on public.history_files to authenticated;
create policy read_admin on public.history_files for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- what is ready to move ----------
-- the oldest flight weeks, in any world that has started, whose rows are past their time in the database
create or replace function public.history_next(p_limit int default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('world', x.world_id, 'week', x.week, 'rows', x.n) order by x.week, x.world_id), '[]'::jsonb)
    from (select w.id as world_id, h.week, count(*) as n
            from public.worlds w
            join public.routes r on r.world_id = w.id
            join public.route_week_history h on h.route_id = r.id and h.week < game.week_of(w.game_day) - game.param('history_keep_weeks')::int
           where w.status <> 'setup'
           group by w.id, h.week
           order by h.week, w.id
           limit greatest(1, coalesce(p_limit, game.param('history_batch')::int))) x;
$$;

-- a world's rows for one flight week as text: a heading line, then one line per row, the route named by its airline and
-- airports. The columns are read from the table as it is, so a column added later is in every later file.
-- Travellers, money and seat values are written to three decimals (a quarter smaller once compressed; nothing is counted finer).
create or replace function public.history_take(p_world uuid, p_week int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_cols text[]; v_real boolean[]; v_n int; v_csv text;
begin
  select array_agg(a.attname::text order by a.attnum), array_agg(a.atttypid = 'real'::regtype order by a.attnum) into v_cols, v_real
    from pg_attribute a where a.attrelid = 'public.route_week_history'::regclass and a.attnum > 0 and not a.attisdropped;
  select count(*), string_agg(y.line, E'\n' order by y.code, y.origin, y.dest, y.sell_week) into v_n, v_csv
    from (select al.code, r.origin, r.dest, h.sell_week,
                 al.code || ',' || r.origin || ',' || r.dest || ','
                 || (select string_agg(coalesce(case when c.is_real then trim_scale(round((jj.j ->> c.col)::numeric, 3))::text else jj.j ->> c.col end, ''), ',' order by c.ord)
                       from unnest(v_cols, v_real) with ordinality c(col, is_real, ord)) as line
            from public.routes r
            join public.airlines al on al.id = r.airline_id
            join public.route_week_history h on h.route_id = r.id and h.week = p_week
            cross join lateral (select to_jsonb(h) as j) jj
           where r.world_id = p_world) y;
  return jsonb_build_object('rows', v_n, 'csv', case when v_n > 0 then 'airline,origin,dest,' || array_to_string(v_cols, ',') || E'\n' || v_csv || E'\n' end);
end $$;

-- the file is stored and checked: remove exactly those rows and record the file. A different count means the rows
-- changed since they were taken: nothing is removed and the next call starts again.
create or replace function public.history_done(p_world uuid, p_week int, p_rows int, p_bytes int, p_path text) returns jsonb
language plpgsql security definer set search_path = '' as $$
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
  on conflict (world_id, week) do update set rows = excluded.rows, bytes = excluded.bytes, path = excluded.path, moved_at = now();
  return jsonb_build_object('removed', v_n);
end $$;

revoke all on function public.history_next(int), public.history_take(uuid, int), public.history_done(uuid, int, int, int, text)
  from public, anon, authenticated;
grant execute on function public.history_next(int), public.history_take(uuid, int), public.history_done(uuid, int, int, int, text)
  to service_role;

-- ---------- the scheduler's hourly call ----------
-- Asks the edge function to move what is ready. Never stops the scheduler: no address, no pg_net or a failed call
-- only means the rows wait for the next hour.
create or replace function game.history_call() returns void
language plpgsql security definer set search_path = '' as $$
declare v_url text;
begin
  select nullif(trim(s.value), '') into v_url from game.settings s where s.key = 'functions_url';
  if v_url is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then return; end if;
  if public.history_next(1) = '[]'::jsonb then return; end if;   -- nothing is ready
  execute 'select net.http_post(url := $1, body := ''{}''::jsonb, headers := ''{"Content-Type":"application/json"}''::jsonb, timeout_milliseconds := 120000)'
    using v_url || '/archive';
exception when others then
  null;
end $$;
revoke all on function game.history_call() from public, anon, authenticated;

-- ---------- for the Admin screen ----------
create or replace function public.admin_storage() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform game.require_admin();
  return jsonb_build_object(
    'database_bytes', pg_database_size(current_database()),
    'database_limit_bytes', game.param('plan_db_mb')::bigint * 1024 * 1024,
    'history_bytes', pg_total_relation_size('public.route_week_history'),
    'history_rows', (select count(*) from public.route_week_history),
    'keep_weeks', game.param('history_keep_weeks')::int,
    'files', (select count(*) from public.history_files),
    'files_rows', (select coalesce(sum(f.rows), 0) from public.history_files f),
    'files_bytes', (select coalesce(sum(f.bytes), 0) from public.history_files f),
    'files_limit_bytes', game.param('plan_files_mb')::bigint * 1024 * 1024,
    'last_file_at', (select max(f.moved_at) from public.history_files f),
    'ready_weeks', jsonb_array_length(public.history_next(1000)));
end $$;
revoke all on function public.admin_storage() from public, anon;
grant execute on function public.admin_storage() to authenticated, service_role;


-- game.tick
CREATE OR REPLACE FUNCTION game.tick()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rec record;
  w public.worlds%rowtype;
  v_due int; v_done int := 0; v_n int; v_early boolean;
  v_t1 timestamptz; v_ms int[]; v_from int; v_err text; v_state text; v_ctx text;   -- for engine_runs (0051)
  v_max int := 7 * greatest(1, game.param('tick_max_days')::int / 7);   -- whole weeks
begin
  for rec in
    select x.id, x.name, x.min_players, x.join_deadline,
           (select count(*) from public.airlines a where a.world_id = x.id and not a.is_ai) as players
      from public.worlds x where x.status = 'setup' and x.min_players is not null
  loop
    if rec.players >= rec.min_players then
      begin
        perform game.start_world(rec.id);
        insert into public.news (world_id, game_day, kind, body)
        values (rec.id, 0, 'world', format('%s starts with %s airlines: 13 weeks of pre-launch, then first flights.', rec.name, rec.players));
        if coalesce(game.param('start_first_week'), 0) >= 1 then
          select * into w from public.worlds where id = rec.id;
          update public.worlds set started_at = now() - make_interval(secs => game.clock_seconds(w, 7)) where id = rec.id;
          for i in 1..7 loop perform game.run_day(rec.id); end loop;
        end if;
      exception when others then
        get stacked diagnostics v_err = message_text, v_state = returned_sqlstate, v_ctx = pg_exception_context;
        insert into game.engine_log (world_id, game_day, message) values (rec.id, 0, 'start: ' || sqlerrm);
        insert into public.engine_runs (world_id, from_day, to_day, days, error, sqlstate, context)
        values (rec.id, 0, 0, 0, 'start: ' || v_err, v_state, left(v_ctx, 4000));
      end;
    elsif rec.join_deadline is not null and rec.join_deadline < now() then
      update public.worlds set status = 'ended', closed_at = now() where id = rec.id;
      insert into public.news (world_id, game_day, kind, body)
      values (rec.id, 0, 'world', format('%s closed: %s of the %s players needed joined in time.', rec.name, rec.players, rec.min_players));
    end if;
  end loop;

  for rec in select id from public.worlds where status = 'running' loop
    v_due := game.due_day(rec.id);
    select * into w from public.worlds where id = rec.id;
    v_early := w.turn_mode = 'ready' and w.game_day >= w.prelaunch_weeks * 7 and w.game_day + 7 <= w.season_days
               and v_due < w.game_day + 7
               and exists (select 1 from public.airlines a where a.world_id = w.id and not a.is_ai and a.status = 'active')
               and not exists (select 1 from public.airlines a where a.world_id = w.id and not a.is_ai and a.status = 'active'
                                                              and coalesce(a.ready_day, -1) < w.game_day);
    if v_early then v_due := w.game_day + 7; end if;
    v_n := 0; v_ms := '{}'; v_err := null; v_state := null; v_ctx := null; v_from := w.game_day;
    while v_n < v_max and (select game_day from public.worlds where id = rec.id) < v_due loop
      v_t1 := clock_timestamp();
      begin
        perform game.run_day(rec.id);
      exception when others then
        get stacked diagnostics v_err = message_text, v_state = returned_sqlstate, v_ctx = pg_exception_context;
        insert into game.engine_log (world_id, game_day, message)
        select rec.id, game_day + 1, sqlerrm from public.worlds where id = rec.id;
        exit;
      end;
      v_ms := v_ms || round(extract(epoch from clock_timestamp() - v_t1) * 1000)::int;
      v_n := v_n + 1;
      v_done := v_done + 1;
    end loop;
    if v_n > 0 or v_err is not null then   -- one row per world per run: the days played, each day's time, any error
      insert into public.engine_runs (world_id, from_day, to_day, days, ms, day_ms, error, sqlstate, context)
      values (rec.id, v_from, v_from + v_n, v_n, (select sum(x) from unnest(v_ms) x), v_ms, v_err, v_state, left(v_ctx, 4000));
    end if;
    if v_early then   -- played early: the clock counts the next week from now
      select * into w from public.worlds where id = rec.id;
      update public.worlds set started_at = now() - make_interval(secs => game.clock_seconds(w, w.game_day)), paused_seconds = 0
       where id = rec.id;
    end if;
  end loop;
  if extract(minute from now())::int = 7 then perform game.prune_logs(); end if;   -- once an hour
  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
  return v_done;
end $function$;
