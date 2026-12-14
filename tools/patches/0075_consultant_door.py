# Migration 0075: the consultant's door and passes (spec 14.63; stage 2 of spec section 25).
# Build: python3 -I tools/fnpatch.py tools/patches/0075_consultant_door.py supabase/migrations/0075_consultant_door.sql
# (delete the migration file first: fnpatch reads each function's current definition from the migrations as they stand).

HEAD = r"""-- Migration 0075 (spec 14.63; stage 2 of spec section 25; the owner, 14 Dec 2026, 12:20 IST: "I'll let you take call as
-- to how, what, which, when, why for ai consultant"): THE CONSULTANT'S DOOR AND PASSES. No game rule changes: nothing
-- here is read by the engine.
--   A pass lets a consultant OUTSIDE the game (the owner's own Claude app, any MCP client) read one airline through
--   the edge function `door`, an MCP server. The pass's key is shown once when it is made; the database keeps only
--   its hash. Every call is checked against the pass, fenced to its airline, counted against the day's limits and
--   written to a log. Read only: a consultant recommends, the owner acts in the app.
--   FOR GAME ADMINS FIRST, each for the own airline (admin_pass_create, admin_pass_end): a door for every player is
--   stage 5, and needs its price in the game and its opposite (principle 11) before it is built.
--   What can be asked is 0074's list, unchanged; game.lookup_core now answers for both the in-game consultant
--   (consultant_lookup, same answers and refusals as before) and the door (door_call).

insert into public.game_params (key, num, note) values
  ('door_pass_days', 30, 'The consultant''s door: days a pass lasts (0075)'),
  ('door_passes_max', 3, 'The consultant''s door: most open passes an airline may have (0075)'),
  ('door_calls_day', 300, 'The consultant''s door: most look-ups one pass may make in a day (UTC) (0075)'),
  ('door_quotes_day', 10, 'The consultant''s door: most quotes that sell flight weeks forward one pass may run in a day (UTC); each takes up to 30 seconds (0075)');

-- what a consultant is told when it comes through the door (MCP "instructions"); game values are written in
insert into game.settings (key, value, note) values
('door_brief', 'You are a consultant to one airline in a multiplayer airline business game. All you can see is that airline''s own books, what is public in its world, and what the game''s quotes work out. You can read and try choices (a quote changes nothing); you cannot act: the owner does every action in the game''s app, so when you recommend one, name the action and its fields as the look-up actions lists them. Start with the look-ups actions, overview, selling and routes. Call context for how this game''s airline business works; it was written for a consultant who files a fixed report, so skip what it says about turns and submit_report. An id (route_id, aircraft_id) comes from a look-up; never invent one. A quote that sells flight weeks forward takes up to 30 seconds and this door allows {n:door_quotes_day} a day: keep them for what you are about to recommend. Say of each claim whether it is Certain, Likely or Guessing, and never present a quote as what will happen: it sells to the travellers the airline''s own forecast expects.',
 'what an outside consultant is told when it comes through the door (0075)')
on conflict (key) do nothing;

-- ---------- passes ----------
create table public.consultant_passes (
  id         uuid primary key default gen_random_uuid(),
  world_id   uuid not null references public.worlds (id) on delete cascade,
  airline_id uuid not null references public.airlines (id) on delete cascade,
  made_by    uuid not null,
  label      text not null,                 -- the owner's own note of who holds it; never sent through the door
  made_at    timestamptz not null default now(),
  ends_at    timestamptz not null,
  ended_at   timestamptz,                   -- set when the owner ends it early
  last_at    timestamptz,
  calls      int not null default 0,
  day        date,                          -- the day (UTC) the two counts below belong to
  day_calls  int not null default 0,
  day_quotes int not null default 0
);
create index consultant_passes_airline on public.consultant_passes (airline_id);
alter table public.consultant_passes enable row level security;
grant select on public.consultant_passes to authenticated;
create policy read_own on public.consultant_passes for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));

-- the keys, as hashes only, where no player can read them
create table game.pass_keys (
  pass_id  uuid primary key references public.consultant_passes (id) on delete cascade,
  key_hash text not null unique
);

-- every call through the door, for admins
create table public.door_log (
  id         bigint generated always as identity primary key,
  at         timestamptz not null default now(),
  pass_id    uuid not null references public.consultant_passes (id) on delete cascade,
  airline_id uuid not null,
  name       text not null,
  args       text not null default '',
  chars      int,
  ms         int,
  refused    text,      -- what the consultant was told when it got no answer
  detail     text       -- the real error behind "That look-up failed", for admins
);
create index door_log_at on public.door_log (at);
alter table public.door_log enable row level security;
grant select on public.door_log to authenticated;
create policy read_admin on public.door_log for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

create function game.pass_hash(p_key text) returns text
language sql immutable set search_path to '' as $$
  select encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex')
$$;

-- the pass a key opens, or a refusal
create function game.door_pass(p_key text) returns public.consultant_passes
language plpgsql stable security definer set search_path to '' as $$
declare p public.consultant_passes%rowtype;
begin
  select c.* into p from game.pass_keys k join public.consultant_passes c on c.id = k.pass_id where k.key_hash = game.pass_hash(p_key);
  if not found or p.ended_at is not null or p.ends_at <= now() then raise exception 'This door is closed'; end if;
  return p;
end $$;

create function public.admin_pass_create(p_airline uuid, p_label text default null) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare a public.airlines%rowtype; v_key text; v_id uuid; v_ends timestamptz;
begin
  perform game.require_admin();
  select * into a from public.airlines where id = p_airline;
  if not found or a.user_id is distinct from auth.uid() then raise exception 'Open a door only to your own airline'; end if;
  if (select count(*) from public.consultant_passes c where c.airline_id = a.id and c.ended_at is null and c.ends_at > now())
     >= game.param('door_passes_max') then
    raise exception 'This airline already has % doors open: end one first', game.param('door_passes_max')::int;
  end if;
  v_key := 'door_' || replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  v_ends := now() + make_interval(days => game.param('door_pass_days')::int);
  insert into public.consultant_passes (world_id, airline_id, made_by, label, ends_at)
    values (a.world_id, a.id, auth.uid(), coalesce(nullif(trim(left(p_label, 40)), ''), 'A consultant'), v_ends)
    returning id into v_id;
  insert into game.pass_keys (pass_id, key_hash) values (v_id, game.pass_hash(v_key));
  -- the key leaves the database here and nowhere else. A client sends it as "Authorization: Bearer <key>"; one with
  -- no place for a key may put it at the end of the address instead (<address>/<key>)
  return jsonb_build_object('pass_id', v_id, 'key', v_key, 'ends_at', v_ends,
    'address', coalesce((select nullif(trim(s.value), '') from game.settings s where s.key = 'functions_url'), '') || '/door');
end $$;

create function public.admin_pass_end(p_pass uuid) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform game.require_admin();
  update public.consultant_passes c set ended_at = now()
   where c.id = p_pass and c.ended_at is null
     and c.airline_id in (select id from public.airlines where user_id = auth.uid());
  if not found then raise exception 'No such open door of yours'; end if;
end $$;

-- ---------- one answer for both consultants ----------
-- Everything on the list, answered for one airline. p_ref is what consultant_data knows the asker by: a report's id
-- or, at the door, a pass's id. A quote is fenced here: a route or an aircraft named in the arguments must be the
-- airline's. A fence or a quote's own refusal is raised; the caller turns it into words and takes back its count.
create function game.lookup_core(p_ref uuid, p_airline uuid, p_name text, a jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare l public.consultant_lookups%rowtype; v_out jsonb;
begin
  select * into l from public.consultant_lookups where name = p_name and active;
  if not found then raise exception 'Unknown look-up'; end if;
  if l.kind = 'data' then return public.consultant_data(p_ref, p_name, a); end if;
  if l.kind = 'prompts' then
    return (select coalesce(jsonb_agg(jsonb_build_object('key', q.key, 'title', q.title, 'ask', q.ask, 'read_first', to_jsonb(q.reads)) order by q.sort), '[]'::jsonb)
              from public.consultant_prompts q where q.active);
  end if;
  if l.kind = 'context' then
    if a ->> 'topic' is not null then
      return coalesce((select jsonb_build_object('topic', t.n, 'title', t.title, 'text', t.body) from game.consultant_topics() t
                        where t.n::text = a ->> 'topic' limit 1), jsonb_build_object('error', 'No such topic'));
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('topic', t.n, 'title', t.title) order by t.n), '[]'::jsonb) from game.consultant_topics() t);
  end if;
  if a ->> 'route_id' is not null and not exists (select 1 from public.routes x where x.id::text = a ->> 'route_id' and x.airline_id = p_airline) then
    raise exception 'That is not one of this airline''s routes'; end if;
  if a ->> 'aircraft_id' is not null and not exists (select 1 from public.aircraft x where x.id::text = a ->> 'aircraft_id' and x.airline_id = p_airline) then
    raise exception 'That is not one of this airline''s aircraft'; end if;
  execute 'select (' || l.call || ')::jsonb' using p_airline, a into v_out;
  return coalesce(v_out, jsonb_build_object('error', 'Nothing came back'));
end $$;
revoke all on function game.lookup_core(uuid, uuid, text, jsonb) from public, anon, authenticated;

-- the in-game consultant's way in (0074), now through the same answer: what it returns and refuses is unchanged
create or replace function public.consultant_lookup(p_report uuid, p_name text, p_args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path to '' set statement_timeout to '45s' as $$
declare r public.consultant_reports%rowtype; l public.consultant_lookups%rowtype; a jsonb := coalesce(p_args, '{}'::jsonb);
begin
  select * into r from public.consultant_reports where id = p_report;
  if not found then raise exception 'No such report'; end if;
  select * into l from public.consultant_lookups where name = p_name and active;
  if not found then return jsonb_build_object('error', 'Unknown look-up'); end if;
  if l.kind <> 'quote' then return game.lookup_core(p_report, r.airline_id, p_name, a); end if;
  begin
    if l.slow then
      update public.consultant_reports set quotes = quotes + 1 where id = p_report and quotes < game.param('consultant_quotes_max')::int;
      if not found then return jsonb_build_object('error', 'No more quotes that sell forward in this report: advise from what you have'); end if;
    end if;
    return game.lookup_core(p_report, r.airline_id, p_name, a);
  exception when others then   -- a fence or a quote's own refusal comes back as words; a quote that failed is not counted
    return jsonb_build_object('error', left(sqlerrm, 200));
  end;
end $$;

-- ---------- the door's two calls (the edge function `door`, service role only) ----------
-- what a pass may see listed: the airline's code, the brief, the whole list, the ready questions, the topics
create function public.door_open(p_key text) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare p public.consultant_passes%rowtype;
begin
  p := game.door_pass(p_key);
  return jsonb_build_object(
    'airline_code', (select al.code from public.airlines al where al.id = p.airline_id),
    'brief', game.action_text((select s.value from game.settings s where s.key = 'door_brief')),
    'lookups', public.lookup_list(true),
    'prompts', (select coalesce(jsonb_agg(jsonb_build_object('key', q.key, 'title', q.title, 'ask', q.ask, 'read_first', to_jsonb(q.reads)) order by q.sort), '[]'::jsonb)
                  from public.consultant_prompts q where q.active),
    'topics', (select coalesce(jsonb_agg(jsonb_build_object('topic', t.n, 'title', t.title) order by t.n), '[]'::jsonb) from game.consultant_topics() t),
    'ends_at', p.ends_at);
end $$;
revoke all on function public.door_open(text) from public, anon, authenticated;
grant execute on function public.door_open(text) to service_role;

-- one look-up through the door: checked against the pass, counted against the day, answered, logged
create function public.door_call(p_key text, p_name text, p_args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path to '' set statement_timeout to '45s' as $$
declare
  p public.consultant_passes%rowtype; l public.consultant_lookups%rowtype; a jsonb := coalesce(p_args, '{}'::jsonb);
  v_out jsonb; v_no text; v_detail text; v_t timestamptz := clock_timestamp(); v_day date := (now() at time zone 'utc')::date;
begin
  p := game.door_pass(p_key);
  update public.consultant_passes c set day = v_day, day_calls = 0, day_quotes = 0 where c.id = p.id and c.day is distinct from v_day;
  select * into l from public.consultant_lookups where name = p_name and active;
  if not found then v_no := 'Unknown look-up';
  else
    update public.consultant_passes c set day_calls = c.day_calls + 1, calls = c.calls + 1, last_at = now()
     where c.id = p.id and c.day_calls < game.param('door_calls_day');
    if not found then v_no := 'This door has answered its most for today'; end if;
  end if;
  if v_no is null then
    begin
      if l.slow then
        update public.consultant_passes c set day_quotes = c.day_quotes + 1 where c.id = p.id and c.day_quotes < game.param('door_quotes_day');
        if not found then raise exception 'No more quotes that sell forward through this door today: advise from what you have'; end if;
      end if;
      v_out := game.lookup_core(p.id, p.airline_id, p_name, a);
    exception   -- a refusal the game words itself is passed on; anything else stays inside, in the log
      when raise_exception then v_no := left(sqlerrm, 200);
      when others then v_no := 'That look-up failed'; v_detail := left(sqlstate || ' ' || sqlerrm, 300);
    end;
  end if;
  if v_out is null then v_out := jsonb_build_object('error', coalesce(v_no, 'Nothing came back')); end if;
  insert into public.door_log (pass_id, airline_id, name, args, chars, ms, refused, detail)
    values (p.id, p.airline_id, left(coalesce(p_name, ''), 60), left(a::text, 500), length(v_out::text),
            (extract(epoch from clock_timestamp() - v_t) * 1000)::int, v_no, v_detail);
  return v_out;
end $$;
revoke all on function public.door_call(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.door_call(text, text, jsonb) to service_role;
"""

PATCHES = [
    # at the door a pass's id stands for its airline, where a report's id stands for it in the game
    ('public.consultant_data', [
        ("  select * into r from public.consultant_reports where id = p_report;\n"
         "  if not found then raise exception 'No such report'; end if;\n"
         "  select * into w from public.worlds where id = r.world_id;\n",
         "  select * into r from public.consultant_reports where id = p_report;\n"
         "  if not found then   -- 0075: asked through the door, by a pass\n"
         "    select c.airline_id, c.world_id into r.airline_id, r.world_id from public.consultant_passes c where c.id = p_report;\n"
         "    if not found then raise exception 'No such report'; end if;\n"
         "  end if;\n"
         "  select * into w from public.worlds where id = r.world_id;\n"),
    ]),
    ('game.prune_logs', [
        ("  delete from public.engine_runs where at < now() - v_keep;\n",
         "  delete from public.engine_runs where at < now() - v_keep;\n"
         "  delete from public.door_log where at < now() - v_keep;   -- 0075\n"),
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
