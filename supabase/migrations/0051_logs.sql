-- Migration 0051: logs for troubleshooting (spec 14.39, owner's decision 2 Dec 2026). No rule changes.
--
-- 1. activity_log: every decision, by every airline alike (players, admins and the computer-run airlines), and every
--    change to game values and world settings. Triggers on the tables decisions change record who (the signed-in user,
--    or none for the scheduler and the computer-run airlines), the airline, the world and game day, the function that
--    made the change and the whole chain of functions that called it, the row and each changed column's old and new
--    value. The engine's own bookkeeping (each day's cash, brand, pilots, the week's selling) is not a decision and is
--    not recorded: its results are already in the day and week tables. A change made by hand (a migration, SQL through
--    the Supabase tools) is recorded with no function. Invite codes are recorded as changed, never their value.
-- 2. app_events: what the app saw go wrong (an action the server refused and the message shown, a failed call or read, a
--    screen that crashed) and every attempt to join with an invite code (never the code). public.log_event, capped per
--    user and per hour; argument names that look like secrets are hidden.
-- 3. engine_runs: one row per world each time the scheduler plays days: the days, how long each took, and on an error the
--    message, its SQL state and where it happened (until now only the message, in game.engine_log).
-- 4. Logs are kept 90 days (log_keep_days) and the scheduler's own record of every minute (cron.job_run_details) 30 days;
--    game.tick prunes them once an hour. Admins read all three; players read none (the server never writes these from
--    a player's request except through log_event).

insert into public.game_params (key, num, note) values
('log_keep_days', 90, 'days activity_log, app_events and engine_runs are kept (pruned hourly by game.tick)'),
('log_cron_keep_days', 30, 'days the scheduler''s record of every minute (cron.job_run_details) is kept'),
('log_app_per_hour', 120, 'app events a signed-in player may write an hour (log_event)'),
('log_anon_per_hour', 30, 'app events from the app before sign-in, all together, an hour'),
('log_join_per_hour', 120, 'join attempts recorded an hour, all together')
on conflict (key) do nothing;

-- ---------- 1. every decision ----------
create table public.activity_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default clock_timestamp(),
  tx bigint not null default txid_current(),   -- one action's rows share it (the scheduler's run shares one too)
  world_id uuid, game_day int,
  airline_id uuid, is_bot boolean,             -- is_bot: a computer-run airline
  user_id uuid, api_role text,                 -- the signed-in user and the API role; both empty for the scheduler
  action text,                                 -- the public function or computer-run airline's decision that made it
  via text[],                                  -- every function on the call stack, innermost first
  tbl text not null, op text not null,         -- insert, update, delete
  row_key jsonb, changes jsonb                 -- update: {column: [old, new]}; insert and delete: the row
);
create index activity_log_at on public.activity_log (at);
create index activity_log_airline on public.activity_log (airline_id, at);
create index activity_log_world on public.activity_log (world_id, at);

create or replace function game.log_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb; n jsonb; r jsonb; v_ch jsonb; v_ctx text; v_fns text[]; v_fn text; v_action text; k text;
  v_pk text[] := coalesce(string_to_array(nullif(tg_argv[0], ''), ','), '{}');
  v_skip text[] := coalesce(string_to_array(nullif(tg_argv[1], ''), ','), '{}');
  v_hide text[] := coalesce(string_to_array(nullif(tg_argv[2], ''), ','), '{}');
  v_air uuid; v_world uuid; v_ai boolean; v_day int;
begin
  -- who: the functions on the call stack, innermost first (the first line is this trigger)
  get diagnostics v_ctx = pg_context;
  select array_agg(m[1] order by ord) into v_fns
    from regexp_matches(v_ctx, 'function ([a-z_]+\.[a-z_0-9]+)\(', 'g') with ordinality as x(m, ord);
  v_fns := coalesce(v_fns[2:13], '{}');
  -- the nearest function that decides: a public function (players, admins, and the computer-run airlines, which act
  -- through the same functions) or a computer-run airline's own choice (game.bot_*). The engine's bookkeeping is skipped.
  foreach v_fn in array v_fns loop
    if v_fn ~ '^game\.(run_day|tick|administer|airline_wiped|day_|sell_|ops_week|ops_benchmarks|bank_week|gems_week|fill_pool|start_world|pilot_|rebuild_markets|refresh_regions|aircraft_week_start|airline_first_flight|route_first_flight)' then
      return null;
    end if;
    if v_fn like 'public.%' or v_fn like 'game.bot\_%' then v_action := v_fn; exit; end if;
  end loop;
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  r := coalesce(n, o);
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(e.key, jsonb_build_array(o -> e.key, e.value)) into v_ch
      from jsonb_each(n) e where not (e.key = any (v_skip)) and e.value is distinct from o -> e.key;
    if v_ch is null then return null; end if;   -- only columns not recorded changed
  else
    v_ch := r - v_skip;
  end if;
  foreach k in array v_hide loop
    if v_ch ? k then v_ch := jsonb_set(v_ch, array[k], '"(hidden)"'); end if;
  end loop;
  -- whose: the airline, its world and the game day
  v_air := case when tg_table_name = 'airlines' then (r ->> 'id')::uuid
                when r ? 'airline_id' then coalesce(n ->> 'airline_id', o ->> 'airline_id')::uuid   -- a returned aircraft: whose it was
                when tg_table_name = 'rotations' then (select a.airline_id from public.aircraft a where a.id = (r ->> 'aircraft_id')::uuid) end;
  if v_air is not null then
    select a.world_id, a.is_ai into v_world, v_ai from public.airlines a where a.id = v_air;
  end if;
  v_world := coalesce(v_world, case when tg_table_name = 'worlds' then (r ->> 'id')::uuid else (r ->> 'world_id')::uuid end);
  if v_world is not null then select w.game_day into v_day from public.worlds w where w.id = v_world; end if;
  insert into public.activity_log (world_id, game_day, airline_id, is_bot, user_id, api_role, action, via, tbl, op, row_key, changes)
  values (v_world, v_day, v_air, v_ai, auth.uid(), nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role',
          v_action, v_fns, tg_table_schema || '.' || tg_table_name, lower(tg_op),
          (select jsonb_object_agg(c, r -> c) from unnest(v_pk) c), v_ch);
  return null;
end $$;

-- ---------- 2. what the app saw go wrong, and join attempts ----------
create table public.app_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default clock_timestamp(),
  kind text not null check (kind in ('refused', 'failed', 'crash', 'join')),
  user_id uuid, world_id uuid, airline_id uuid,
  fn text, args jsonb, message text, detail jsonb   -- detail: page, build, timings, stack (from the app)
);
create index app_events_at on public.app_events (at);
create index app_events_user on public.app_events (user_id, at);

-- refused: the server refused an action (the message the player saw); failed: a call or read that did not reach an
-- answer; crash: a screen or script error; join: an invite code checked by the join function (service role only).
-- Returns false when the hour's cap is reached (the event is dropped, never an error).
create or replace function public.log_event(p_kind text, p_fn text default null, p_args jsonb default null,
                                            p_message text default null, p_detail jsonb default null) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_args jsonb := p_args; v_detail jsonb := p_detail; v_air uuid; v_world uuid; v_n int; v_cap numeric;
begin
  if p_kind is null or p_kind not in ('refused', 'failed', 'crash', 'join') then raise exception 'Unknown kind of event'; end if;
  if p_kind = 'join' and not game.is_server() then raise exception 'Only the join function records join attempts'; end if;
  if p_kind = 'join' then
    v_cap := game.param('log_join_per_hour');
    select count(*) into v_n from public.app_events where kind = 'join' and at > now() - interval '1 hour';
  elsif v_uid is not null then
    v_cap := game.param('log_app_per_hour');
    select count(*) into v_n from public.app_events where user_id = v_uid and at > now() - interval '1 hour';
  else
    v_cap := game.param('log_anon_per_hour');
    select count(*) into v_n from public.app_events where user_id is null and kind <> 'join' and at > now() - interval '1 hour';
  end if;
  if v_n >= v_cap then return false; end if;
  if jsonb_typeof(v_args) = 'object' then   -- never keep a secret: invite codes, passwords, tokens, keys
    select jsonb_object_agg(e.key, case when e.key ~* '(invite|password|token|secret|apikey|api_key)' then '"(hidden)"'::jsonb else e.value end)
      into v_args from jsonb_each(v_args) e;
    if v_args ? 'p_airline' and v_args ->> 'p_airline' ~ '^[0-9a-f-]{36}$' then
      select a.id, a.world_id into v_air, v_world from public.airlines a
       where a.id = (v_args ->> 'p_airline')::uuid and (a.user_id = v_uid or game.is_server());
    end if;
    if v_world is null and v_args ->> 'p_world' ~ '^[0-9a-f-]{36}$' then
      select w.id into v_world from public.worlds w where w.id = (v_args ->> 'p_world')::uuid;
    end if;
  end if;
  if length(v_args::text) > 4000 then v_args := jsonb_build_object('cut', length(v_args::text)); end if;
  if length(v_detail::text) > 8000 then v_detail := jsonb_build_object('cut', length(v_detail::text), 'start', left(v_detail::text, 7000)); end if;
  insert into public.app_events (kind, user_id, world_id, airline_id, fn, args, message, detail)
  values (p_kind, v_uid, v_world, v_air, left(p_fn, 80), v_args, left(p_message, 1000), v_detail);
  return true;
end $$;

-- ---------- 3. the scheduler's runs ----------
create table public.engine_runs (
  id bigint generated always as identity primary key,
  at timestamptz not null default clock_timestamp(),
  world_id uuid not null,
  from_day int, to_day int, days int not null default 0,
  ms int, day_ms int[],                        -- the whole run and each day, in milliseconds
  error text, sqlstate text, context text      -- on an error: the message, its SQL state and the call stack where it happened
);
create index engine_runs_at on public.engine_runs (at);
create index engine_runs_world on public.engine_runs (world_id, at);

-- ---------- 4. keeping them small ----------
create or replace function game.prune_logs() returns void
language plpgsql security definer set search_path = '' as $$
declare v_keep interval := make_interval(days => game.param('log_keep_days')::int);
begin
  delete from public.activity_log where at < now() - v_keep;
  delete from public.app_events where at < now() - v_keep;
  delete from public.engine_runs where at < now() - v_keep;
  begin   -- the scheduler's own record of every minute (pg_cron), where there is one; never stop the scheduler over it
    if to_regclass('cron.job_run_details') is not null then
      execute 'delete from cron.job_run_details where end_time < now() - $1'
        using make_interval(days => game.param('log_cron_keep_days')::int);
    end if;
  exception when others then null;
  end;
end $$;

-- admins read the logs; nobody writes them but the triggers, log_event and the scheduler
alter table public.activity_log enable row level security;
alter table public.app_events enable row level security;
alter table public.engine_runs enable row level security;
revoke all on public.activity_log, public.app_events, public.engine_runs from anon, authenticated;
grant select on public.activity_log, public.app_events, public.engine_runs to authenticated;
create policy read_admin on public.activity_log for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));
create policy read_admin on public.app_events for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));
create policy read_admin on public.engine_runs for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));
revoke all on function public.log_event(text, text, jsonb, text, jsonb) from public;
grant execute on function public.log_event(text, text, jsonb, text, jsonb) to anon, authenticated, service_role;
revoke all on function game.log_change(), game.prune_logs() from public, anon, authenticated;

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
  return v_done;
end $function$;

-- ---------- the triggers ----------
create trigger log_change after insert or update or delete on public.airlines for each row execute function game.log_change('id', 'brand,otp,brand_target,brand_day', '');
create trigger log_change after insert or update or delete on public.airline_finance for each row execute function game.log_change('airline_id', '', '');
create trigger log_change after insert or update or delete on public.airline_ops for each row execute function game.log_change('airline_id', '', '');
create trigger log_change after insert or update or delete on public.airline_extras for each row execute function game.log_change('airline_id,product_id', '', '');
create trigger log_change after insert or update or delete on public.bases for each row execute function game.log_change('airline_id,iata', '', '');
create trigger log_change after insert or update or delete on public.routes for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.route_plans for each row execute function game.log_change('route_id', '', '');
create trigger log_change after insert or update or delete on public.rotations for each row execute function game.log_change('aircraft_id,route_id', '', '');
create trigger log_change after insert or update or delete on public.aircraft for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.aircraft_terms for each row execute function game.log_change('aircraft_id', '', '');
create trigger log_change after insert or update or delete on public.fuel_hedges for each row execute function game.log_change('airline_id,week', '', '');
create trigger log_change after insert or update or delete on public.usd_hedges for each row execute function game.log_change('airline_id,week', '', '');
create trigger log_change after insert or update or delete on public.route_studies for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.hub_studies for each row execute function game.log_change('id', 'result', '');
create trigger log_change after insert or update or delete on game.bot_plan for each row execute function game.log_change('route_id', '', '');
create trigger log_change after insert or update or delete on public.worlds for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.world_params for each row execute function game.log_change('world_id,key', '', '');
create trigger log_change after insert or update or delete on public.world_secrets for each row execute function game.log_change('world_id', '', 'invite_code');
create trigger log_change after insert or update or delete on public.game_params for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.profiles for each row execute function game.log_change('user_id', '', '');
create trigger log_change after insert or update or delete on public.events for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.bot_airlines for each row execute function game.log_change('code', '', '');
create trigger log_change after insert or update or delete on public.bot_network for each row execute function game.log_change('code,origin,dest', '', '');
create trigger log_change after insert or update or delete on public.bot_strategy_mix for each row execute function game.log_change('code,strategy', '', '');
create trigger log_change after insert or update or delete on public.rm_strategies for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.maint_plans for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.op_styles for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.pos_options for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.regions for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.world_options for each row execute function game.log_change('setting,option', '', '');
create trigger log_change after insert or update or delete on public.gem_kinds for each row execute function game.log_change('key', '', '');
create trigger log_change after insert or update or delete on public.demand_events for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.seat_limits for each row execute function game.log_change('country', '', '');
create trigger log_change after insert or update or delete on public.ancillary_products for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.aircraft_types for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.pilot_families for each row execute function game.log_change('id', '', '');
create trigger log_change after insert or update or delete on public.season_factors for each row execute function game.log_change('month', '', '');
create trigger log_change after insert or update or delete on public.intl_affinity for each row execute function game.log_change('india_region,foreign_region', '', '');
create trigger log_change after insert or update or delete on public.airspace_detours for each row execute function game.log_change('region', '', '');
create trigger log_change after insert or update or delete on public.consultant_playbook for each row execute function game.log_change('version', 'body', '');
