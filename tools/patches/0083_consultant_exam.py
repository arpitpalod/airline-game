# Migration 0083: reports with no clock, and the consultant exam (spec 25.10; consultant firms, step 5 of 5).
# Build: python3 -I tools/fnpatch.py tools/patches/0083_consultant_exam.py supabase/migrations/0083_consultant_exam.sql
# (delete the migration file first: fnpatch reads each function's current definition from the migrations as they stand).

HEAD = r"""-- Migration 0083 (spec 25.10; the consultant firms, step 5 of 5; the owner, 16 Dec 2026, 20:57 IST: "let's remove that 60
-- seconds cap on waiting. Players can hold on much longer than that" and "Go ahead start coding"). No game rule changes:
-- nothing here is read by the engine.
--
-- 1. REPORTS WITH NO CLOCK. A run of an edge function stops at 150 seconds on the Free plan; a report used to be cut to
--    fit one run (asked for at 85 seconds, given up at 140, each model given 60 seconds before the next was tried). Now a
--    report goes on in a fresh run of the function whenever the one it is in is nearly out of time: the conversation is
--    kept in game.consultant_states and handed over with a one-time key (public.consultant_hold, public.consultant_resume;
--    service role only). A model gets the band's wait if one is set, else as long as one run allows (ai_bands.wait_seconds
--    is now empty for every band). A report has every turn and quote of its band; it stops at consultant_max_minutes (G, 30).
--    consultant_reports.alive_at is its last sign of life (each turn's trace, each hand-over): a report silent for
--    consultant_stall_minutes (G, 10) never finished, and its fee comes back (it was 10 minutes from its start).
-- 2. THE EXAM. Proves whether the firms differ. public.admin_exam_start(world) (game admins; the world must be paused, so
--    every report reads the same week): the exam_airlines (G, 5) airlines with the most revenue over 28 days, every firm
--    with models writes a whole-airline report on each (public.consultant_exam_open, service role: the edge function
--    opens them one at a time per firm; no fee, no hire, no limit, never in the firm's knowledge bank). Then
--    game.exam_score_step (pg_cron every minute, one run a call) runs the world exam_weeks (G, 4) game weeks forward from
--    where it stands, rolled back every time: once untouched, then once per firm and airline with that report's actions
--    applied (game.exam_apply, through the same public functions a player's "Do it" calls). Every run starts from the
--    same random seed. A firm's score on an airline is its operating result over those weeks less the untouched run's.
--    game.exam_result: each firm's average, its spread, and whether the order is clear. Tables public.consultant_exams
--    and public.consultant_exam_runs (admins read). If the world moves before the scoring ends, the exam fails.
-- Edge function consultant VERSION 8 (deploy after the migration is live; JWT checks OFF: the database checks who may
-- do what, and a hand-over carries its own one-time key).

insert into public.game_params (key, num, note) values
('consultant_stall_minutes', 10, 'A report with no sign of life for this many minutes never finished: failed, fee back (0083)'),
('consultant_max_minutes', 30, 'A report stops after this many minutes, however many turns are left (0083)'),
('exam_airlines', 5, 'The consultant exam: how many airlines, the most revenue over 28 days first (0083)'),
('exam_weeks', 4, 'The consultant exam: game weeks each airline is run forward (0083)'),
('exam_stall_minutes', 30, 'The consultant exam: with no report written for this many minutes, it is scored with what it has (0083)')
on conflict (key) do nothing;

-- the owner, 16 Dec 2026: no 60-second limit on a model; the edge function gives one as long as a run allows
alter table public.ai_bands alter column wait_seconds drop not null, alter column wait_seconds drop default;
update public.ai_bands set wait_seconds = null;

alter table public.consultant_reports add column alive_at timestamptz;   -- the last sign of life (0083)

-- a report's conversation between two runs of the edge function (service role only: the game schema is not served)
create table game.consultant_states (
  report_id uuid primary key references public.consultant_reports (id) on delete cascade,
  hop       int not null,              -- the run that may take it
  key_hash  text not null,             -- SHA-256 of the one-time key the run is handed
  state     jsonb not null,
  saved_at  timestamptz not null default now()
);

create function public.consultant_hold(p_report uuid, p_hop int, p_key_hash text, p_state jsonb) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not exists (select 1 from public.consultant_reports where id = p_report and status = 'working') then
    raise exception 'No report is being written with that id';
  end if;
  insert into game.consultant_states (report_id, hop, key_hash, state) values (p_report, p_hop, p_key_hash, p_state)
  on conflict (report_id) do update set hop = excluded.hop, key_hash = excluded.key_hash, state = excluded.state, saved_at = now();
  update public.consultant_reports set alive_at = now() where id = p_report;
end $$;
revoke all on function public.consultant_hold(uuid, int, text, jsonb) from public, anon, authenticated;
grant execute on function public.consultant_hold(uuid, int, text, jsonb) to service_role;

-- taken once: the row goes as it is handed over, so a second call with the same key finds nothing
create function public.consultant_resume(p_report uuid, p_hop int, p_key_hash text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v jsonb;
begin
  if not exists (select 1 from public.consultant_reports where id = p_report and status = 'working') then return null; end if;
  delete from game.consultant_states where report_id = p_report and hop = p_hop and key_hash = p_key_hash returning state into v;
  if v is not null then update public.consultant_reports set alive_at = now() where id = p_report; end if;
  return v;
end $$;
revoke all on function public.consultant_resume(uuid, int, text) from public, anon, authenticated;
grant execute on function public.consultant_resume(uuid, int, text) to service_role;

-- ---------- the exam ----------
create table public.consultant_exams (
  id          uuid primary key default gen_random_uuid(),
  world_id    uuid not null references public.worlds (id) on delete cascade,
  game_day    int not null,                -- the day it reads, and runs forward from
  weeks       int not null,
  seed        double precision not null,   -- every run starts from it
  firms       text[] not null,             -- strongest band first
  airlines    uuid[] not null,             -- the most revenue over 28 days first
  status      text not null default 'writing' check (status in ('writing', 'scoring', 'done', 'failed')),
  created_by  uuid,
  created_at  timestamptz not null default now(),
  scoring_at  timestamptz,
  done_at     timestamptz,
  result      jsonb,
  note        text
);
create table public.consultant_exam_runs (
  id          uuid primary key default gen_random_uuid(),
  exam_id     uuid not null references public.consultant_exams (id) on delete cascade,
  firm        text references public.consultant_firms (key),   -- null: the untouched run
  airline_id  uuid references public.airlines (id) on delete cascade,
  rank        int,
  report_id   uuid references public.consultant_reports (id) on delete set null,
  status      text not null default 'waiting' check (status in ('waiting', 'writing', 'written', 'failed', 'scored')),
  applied     jsonb,     -- each action of the report, and its refusal if the game refused it
  result      jsonb,     -- each exam airline's operating result and ticket money over the weeks run
  ms          int,
  note        text,
  done_at     timestamptz
);
create index consultant_exam_runs_exam on public.consultant_exam_runs (exam_id);
alter table public.consultant_reports add column exam_id uuid references public.consultant_exams (id) on delete set null;
alter table public.consultant_exams enable row level security;
alter table public.consultant_exam_runs enable row level security;
revoke all on public.consultant_exams, public.consultant_exam_runs from anon, authenticated;
grant select on public.consultant_exams, public.consultant_exam_runs to authenticated;
create policy read_admin on public.consultant_exams for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));
create policy read_admin on public.consultant_exam_runs for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- a game admin starts it (through the edge function, which then opens the reports)
create function public.admin_exam_start(p_world uuid) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype; v_firms text[]; v_air uuid[]; v_id uuid;
begin
  perform game.require_admin();
  select * into rw from public.worlds where id = p_world for update;
  if not found then raise exception 'No such world'; end if;
  if rw.status <> 'paused' then raise exception 'Pause the world first: every report must read the same week'; end if;
  if exists (select 1 from public.consultant_exams where world_id = p_world and status in ('writing', 'scoring')) then
    raise exception 'An exam is already running in this world';
  end if;
  if coalesce(game.ai_month_share(), 0) >= 1 then raise exception 'This month''s AI budget is spent'; end if;
  select array_agg(f.key order by f.sort) into v_firms from public.consultant_firms f
   where f.active and f.band is not null and exists (select 1 from public.ai_models m where m.band = f.band and m.active);
  if coalesce(array_length(v_firms, 1), 0) < 2 then raise exception 'Fewer than two firms have models to write with'; end if;
  select array_agg(x.id order by x.rev desc, x.id) into v_air
    from (select a.id, game.revenue_28d(a.id) as rev from public.airlines a where a.world_id = p_world and a.status = 'active'
           order by 2 desc, a.id limit game.param('exam_airlines')::int) x where x.rev > 0;
  if v_air is null then raise exception 'No airline has sold tickets in the last 28 days'; end if;
  insert into public.consultant_exams (world_id, game_day, weeks, seed, firms, airlines, created_by)
  values (p_world, rw.game_day, game.param('exam_weeks')::int, random() * 2 - 1, v_firms, v_air, auth.uid()) returning id into v_id;
  insert into public.consultant_exam_runs (exam_id, firm, airline_id, rank) values (v_id, null, null, 0);
  insert into public.consultant_exam_runs (exam_id, firm, airline_id, rank)
  select v_id, f.f, a.a, a.n from unnest(v_firms) f(f) cross join unnest(v_air) with ordinality a(a, n);
  return jsonb_build_object('exam_id', v_id, 'firms', to_jsonb(v_firms), 'airlines', array_length(v_air, 1));
end $$;
revoke all on function public.admin_exam_start(uuid) from public, anon;
grant execute on function public.admin_exam_start(uuid) to authenticated;

-- the next report a firm writes for the exam: what consultant_start hands the edge function, or null when it has none left
create function public.consultant_exam_open(p_exam uuid, p_firm text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare e public.consultant_exams%rowtype; r public.consultant_exam_runs%rowtype; v jsonb;
begin
  select * into e from public.consultant_exams where id = p_exam;
  if not found or e.status <> 'writing' then return null; end if;
  loop
    select * into r from public.consultant_exam_runs where exam_id = p_exam and firm = p_firm and status = 'waiting'
     order by rank limit 1 for update skip locked;
    if not found then return null; end if;
    begin
      perform set_config('game.exam', jsonb_build_object('exam_id', p_exam, 'firm', p_firm)::text, true);
      v := public.consultant_start(r.airline_id, null);
      perform set_config('game.exam', '', true);
      update public.consultant_exam_runs set status = 'writing', report_id = (v ->> 'report_id')::uuid where id = r.id;
      return v;
    exception when others then   -- this airline cannot have its report: the next one
      update public.consultant_exam_runs set status = 'failed', note = left(sqlerrm, 300), done_at = now() where id = r.id;
      perform game.exam_check(p_exam);
    end;
  end loop;
end $$;
revoke all on function public.consultant_exam_open(uuid, text) from public, anon, authenticated;
grant execute on function public.consultant_exam_open(uuid, text) to service_role;

-- every report written or failed: the exam is ready to score
create function game.exam_check(p_exam uuid) returns void
language sql security definer set search_path to '' as $$
  update public.consultant_exams set status = 'scoring', scoring_at = now()
   where id = p_exam and status = 'writing'
     and not exists (select 1 from public.consultant_exam_runs x where x.exam_id = p_exam and x.firm is not null and x.status in ('waiting', 'writing'));
$$;

-- one action of a report, as a player's "Do it" runs it: the register's fields become the function's arguments.
-- Returns null when done, or the game's refusal.
create function game.exam_apply(p_airline uuid, p_action jsonb) returns text
language plpgsql security definer set search_path to '' as $$
declare reg public.player_actions%rowtype; f jsonb; v jsonb; v_type text; v_lit text; v_parts text[] := array[]::text[];
begin
  select * into reg from public.player_actions where fn = p_action ->> 'fn' and consultant;
  if not found then return 'not an action a consultant may advise'; end if;
  for f in select x from jsonb_array_elements(reg.fields) x loop
    v := p_action -> 'args' -> (f ->> 'name');
    if v is null or jsonb_typeof(v) = 'null' then continue; end if;
    select format_type(a.t, null) into v_type
      from pg_proc p cross join lateral unnest(p.proargnames, p.proargtypes::oid[]) a(n, t)
     where p.pronamespace = 'public'::regnamespace and p.proname = reg.fn and a.n = f ->> 'arg' limit 1;
    if v_type is null then continue; end if;
    v_lit := case when jsonb_typeof(v) = 'array' then '{' || (select string_agg(e, ',') from jsonb_array_elements_text(v) e) || '}'
                  when v_type in ('json', 'jsonb') then v::text else v #>> '{}' end;
    v_parts := v_parts || format('%I => %L::%s', f ->> 'arg', v_lit, v_type);
  end loop;
  execute format('select public.%I(%s)', reg.fn, array_to_string(array['p_airline => ' || quote_literal(p_airline) || '::uuid'] || v_parts, ', '));
  return null;
exception when others then
  return left(sqlerrm, 300);
end $$;
revoke all on function game.exam_apply(uuid, jsonb) from public, anon, authenticated;

-- each exam airline's operating result and ticket money from day p_from to p_to (in the run that wrote them)
create function game.exam_books(p_airlines uuid[], p_from int, p_to int) returns jsonb
language sql stable set search_path to '' as $$
  select coalesce(jsonb_object_agg(x.a, jsonb_build_object('op', round(x.op), 'tickets', round(x.tickets))), '{}'::jsonb)
    from (select a.a, coalesce(sum(d.rev_ticket + d.rev_anc - (d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent + d.c_slots + d.c_dist
                                   + d.c_marketing + d.c_overhead + d.c_other + d.c_depr + d.c_insurance)), 0) as op,
                 coalesce(sum(d.rev_ticket), 0) as tickets
            from unnest(p_airlines) a(a)
            left join public.airline_daily d on d.airline_id = a.a and d.game_day between p_from and p_to
           group by a.a) x
$$;

-- the exam's verdict: each firm's gain on each airline against the untouched run, its average and spread, and whether
-- the firms come out in the order of their bands by more than the luck between airlines
create function game.exam_result(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare e public.consultant_exams%rowtype; base jsonb; v_firms jsonb := '[]'; f text; v_rows jsonb; v_n int; v_mean numeric; v_sd numeric;
        v_prev jsonb; v_order jsonb := '[]'; v_clear boolean := true; v_right boolean := true; v_gap numeric; v_luck numeric; x jsonb;
begin
  select * into e from public.consultant_exams where id = p_exam;
  select result into base from public.consultant_exam_runs where exam_id = p_exam and firm is null and status = 'scored';
  if base is null then return jsonb_build_object('error', 'The untouched run did not finish'); end if;
  foreach f in array e.firms loop
    select coalesce(jsonb_agg(jsonb_build_object('airline', a.code, 'rank', r.rank, 'status', r.status, 'actions', jsonb_array_length(coalesce(r.applied, '[]')),
             'refused', (select count(*) from jsonb_array_elements(coalesce(r.applied, '[]')) z where z ->> 'refused' is not null),
             'gain_inr', case when r.status = 'scored' then (r.result -> r.airline_id::text ->> 'op')::numeric - (base -> r.airline_id::text ->> 'op')::numeric end,
             'tickets_inr', case when r.status = 'scored' then (r.result -> r.airline_id::text ->> 'tickets')::numeric - (base -> r.airline_id::text ->> 'tickets')::numeric end)
             order by r.rank), '[]')
      into v_rows from public.consultant_exam_runs r join public.airlines a on a.id = r.airline_id where r.exam_id = p_exam and r.firm = f;
    select count(*), avg((z ->> 'gain_inr')::numeric), coalesce(stddev_samp((z ->> 'gain_inr')::numeric), 0)
      into v_n, v_mean, v_sd from jsonb_array_elements(v_rows) z where z ->> 'gain_inr' is not null;
    x := jsonb_build_object('firm', f, 'name', (select name from public.consultant_firms where key = f),
           'band', (select band from public.consultant_firms where key = f), 'scored', v_n, 'average_inr', round(v_mean), 'spread_inr', round(v_sd),
           'airlines', v_rows);
    v_firms := v_firms || x;
    if v_prev is not null then
      if v_n = 0 or (v_prev ->> 'scored')::int = 0 then v_right := false; v_clear := false; v_gap := null; v_luck := null;
      else
        v_gap := (v_prev ->> 'average_inr')::numeric - v_mean;
        v_luck := sqrt(power((v_prev ->> 'spread_inr')::numeric, 2) / (v_prev ->> 'scored')::int + power(v_sd, 2) / v_n);
        if v_gap <= 0 then v_right := false; v_clear := false; elsif v_gap <= v_luck then v_clear := false; end if;
      end if;
      v_order := v_order || jsonb_build_object('above', v_prev ->> 'name', 'below', x ->> 'name', 'gap_inr', round(v_gap), 'luck_inr', round(v_luck));
    end if;
    v_prev := x;
  end loop;
  return jsonb_build_object('weeks', e.weeks, 'firms', v_firms, 'order', v_order,
    'verdict', case when v_clear then 'clear' when v_right then 'right order, not clear' else 'not in the order of their models' end);
end $$;

-- the scorer: pg_cron calls it every minute; it does one run (about two minutes live) and returns what it did
create function game.exam_score_step() returns text
language plpgsql security definer set search_path to '' set statement_timeout to '20min' as $$
declare e public.consultant_exams%rowtype; rw public.worlds%rowtype; r public.consultant_exam_runs%rowtype; rep public.consultant_reports%rowtype;
        a jsonb; v_applied jsonb; v_res jsonb; v_err text; v_t timestamptz; v_why text;
begin
  if not pg_try_advisory_xact_lock(hashtext('consultant exam')) then return 'busy'; end if;
  -- reports of an exam that went silent never finish; an exam with nothing written for a while is scored with what it has
  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')
     from public.consultant_reports x join public.consultant_exams y on y.id = x.exam_id
    where y.status = 'writing' and x.status = 'working'
      and coalesce(x.alive_at, x.created_at) < now() - make_interval(mins => game.param('consultant_stall_minutes')::int);
  update public.consultant_exam_runs x set status = 'failed', note = 'Not written in time', done_at = now()
    from public.consultant_exams y
   where y.id = x.exam_id and y.status = 'writing' and x.status = 'waiting'
     and greatest(y.created_at, (select max(coalesce(z.alive_at, z.created_at)) from public.consultant_reports z where z.exam_id = y.id))
         < now() - make_interval(mins => game.param('exam_stall_minutes')::int);
  perform game.exam_check(y.id) from public.consultant_exams y where y.status = 'writing';
  select * into e from public.consultant_exams where status = 'scoring' order by scoring_at limit 1;
  if not found then return 'idle'; end if;
  select * into rw from public.worlds where id = e.world_id;
  if rw.game_day <> e.game_day or rw.status <> 'paused' then
    update public.consultant_exams set status = 'failed', done_at = now(),
           note = 'The world was resumed or moved on before the exam was scored: pause it and run the exam again' where id = e.id;
    return 'failed';
  end if;
  select * into r from public.consultant_exam_runs where exam_id = e.id and firm is null and status = 'waiting';
  if not found then
    select x.* into r from public.consultant_exam_runs x where x.exam_id = e.id and x.firm is not null and x.status = 'written'
     order by array_position(e.firms, x.firm), x.rank limit 1;
  end if;
  if r.id is null then
    update public.consultant_exams set status = 'done', done_at = now(), result = game.exam_result(e.id) where id = e.id;
    return 'done';
  end if;
  v_applied := '[]'; v_res := null; v_err := null; v_t := clock_timestamp();
  begin
    update public.worlds set status = 'running' where id = e.world_id;   -- only inside this run, which is rolled back
    perform setseed(e.seed);
    if r.firm is not null then
      select * into rep from public.consultant_reports where id = r.report_id;
      for a in select z from jsonb_array_elements(coalesce(rep.report -> 'actions', '[]')) z loop
        v_why := game.exam_apply(r.airline_id, a);
        v_applied := v_applied || jsonb_build_object('fn', a ->> 'fn', 'title', a ->> 'title', 'refused', v_why);
      end loop;
    end if;
    for i in 1 .. e.weeks * 7 loop perform game.run_day(e.world_id); end loop;
    v_res := game.exam_books(e.airlines, e.game_day + 1, e.game_day + e.weeks * 7);
    raise exception 'consultant exam: rolled back';
  exception when others then
    if sqlerrm <> 'consultant exam: rolled back' then v_err := left(sqlerrm, 300); end if;
  end;
  update public.consultant_exam_runs set status = case when v_err is null then 'scored' else 'failed' end, applied = v_applied,
         result = v_res, note = v_err, ms = round(extract(epoch from clock_timestamp() - v_t) * 1000), done_at = now()
   where id = r.id;
  if r.firm is null and v_err is not null then
    update public.consultant_exams set status = 'failed', done_at = now(), note = 'The untouched run failed: ' || v_err where id = e.id;
  end if;
  return coalesce(r.firm, 'untouched') || case when v_err is null then ' scored' else ' failed: ' || v_err end;
end $$;
revoke all on function game.exam_score_step() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('exam-score', '* * * * *', 'select game.exam_score_step()');
  end if;
end $$;
"""

PATCHES = [
    ('public.consultant_trace', [
        ("  on conflict (report_id) do update set updated_at = now(), chars = excluded.chars, trace = excluded.trace;\n",
         "  on conflict (report_id) do update set updated_at = now(), chars = excluded.chars, trace = excluded.trace;\n"
         "  update public.consultant_reports set alive_at = now() where id = p_report;   -- 0083: a sign of life\n"),
    ]),
    ('public.consultant_status', [
        ("    'busy', exists (select 1 from public.consultant_reports where airline_id = p_airline and status = 'working'\n"
         "                     and created_at > now() - interval '10 minutes'));\n",
         "    'busy', exists (select 1 from public.consultant_reports where airline_id = p_airline and status = 'working'\n"
         "                     and coalesce(alive_at, created_at) > now() - make_interval(mins => game.param('consultant_stall_minutes')::int)));   -- 0083\n"),
    ]),
    ('public.consultant_finish', [
        ("  if p_ok and r.firm is not null and r.firm <> 'independent' then   -- 0081: what the report teaches its firm\n",
         "  delete from game.consultant_states where report_id = p_report;   -- 0083\n"
         "  if r.exam_id is not null then   -- 0083: an exam report teaches its firm nothing; the exam moves on\n"
         "    update public.consultant_exam_runs set status = case when p_ok then 'written' else 'failed' end,\n"
         "           note = case when p_ok then null else left(p_error, 300) end, done_at = now() where report_id = p_report;\n"
         "    perform game.exam_check(r.exam_id);\n"
         "  end if;\n"
         "  if p_ok and r.firm is not null and r.firm <> 'independent' and r.exam_id is null then   -- 0081: what the report teaches its firm\n"),
    ]),
    ('public.consultant_start', [
        ("        v_book boolean := false;   -- 0081: the firm has a casebook to show\n",
         "        v_book boolean := false;   -- 0081: the firm has a casebook to show\n"
         "        v_exam jsonb := nullif(current_setting('game.exam', true), '')::jsonb;   -- 0083: set by consultant_exam_open\n"),
        ("  if auth.uid() is null then raise exception 'Sign in first'; end if;\n",
         "  if auth.uid() is null and v_exam is null then raise exception 'Sign in first'; end if;\n"),
        ("  -- a report still 'working' after 10 minutes never finished (the edge function stops at 150 seconds): fee back\n"
         "  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')\n"
         "     from public.consultant_reports x where x.airline_id = p_airline and x.status = 'working' and x.created_at < now() - interval '10 minutes';\n"
         "  s := public.consultant_status(p_airline);\n"
         "  if (s ->> 'busy')::boolean then raise exception 'A report for this airline is already being written'; end if;\n"
         "  if not (s ->> 'can_ask')::boolean then raise exception '%', s ->> 'reason'; end if;\n",
         "  -- a report with no sign of life for a while never finished: fee back (0083: from its last sign of life, not its start)\n"
         "  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')\n"
         "     from public.consultant_reports x where x.airline_id = p_airline and x.status = 'working'\n"
         "      and coalesce(x.alive_at, x.created_at) < now() - make_interval(mins => game.param('consultant_stall_minutes')::int);\n"
         "  if v_exam is null then\n"
         "    s := public.consultant_status(p_airline);\n"
         "    if (s ->> 'busy')::boolean then raise exception 'A report for this airline is already being written'; end if;\n"
         "    if not (s ->> 'can_ask')::boolean then raise exception '%', s ->> 'reason'; end if;\n"
         "  else\n"
         "    s := jsonb_build_object('fee_inr', 0);   -- 0083: an exam report: no fee, no limit, no hire\n"
         "  end if;\n"),
        ("  if p_band is not null and not exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin) then\n",
         "  if p_band is not null and v_exam is null and not exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin) then\n"),
        ("  h := game.hire_now(p_airline);\n",
         "  if v_exam is null then h := game.hire_now(p_airline); end if;\n"),
        ("  v_band := coalesce(p_band, v_band, (select value from game.settings where key = 'consultant_band'), 'mid');\n",
         "  if v_exam is not null then   -- 0083: the exam's firm writes with its own band, for the whole airline\n"
         "    select f.key, f.band into v_firm, v_band from public.consultant_firms f where f.key = v_exam ->> 'firm';\n"
         "  end if;\n"
         "  v_band := coalesce(p_band, v_band, (select value from game.settings where key = 'consultant_band'), 'mid');\n"),
        ("  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook, band, hire_id, firm)\n"
         "  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, v_models -> 0 ->> 'id', pb.version, v_band, h.id, v_firm) returning id into v_id;\n",
         "  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook, band, hire_id, firm, exam_id, alive_at)\n"
         "  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, v_models -> 0 ->> 'id', pb.version, v_band, h.id, v_firm,\n"
         "          (v_exam ->> 'exam_id')::uuid, now()) returning id into v_id;   -- 0083\n"),
        ("                                                      when h.id is not null then E'\\n\\n## The area you were hired for\\n\\nYou were hired for the whole airline. Look at every department and lead with what costs the most.'\n",
         "                                                      when h.id is not null or v_exam is not null then E'\\n\\n## The area you were hired for\\n\\nYou were hired for the whole airline. Look at every department and lead with what costs the most.'\n"),
        ("                            'max_turns', bd.max_turns,\n",
         "                            'max_turns', bd.max_turns,\n"
         "                            'max_minutes', game.param('consultant_max_minutes'),   -- 0083: a report has no clock but this\n"
         "                            'exam', v_exam,\n"),
    ]),
]

TAIL = r"""
do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
"""
