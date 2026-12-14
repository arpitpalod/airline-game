-- Migration 0074 (spec 14.62; stage 1 of spec section 25; the owner's "Yes please" of 13 Dec 2026, 11:22 IST):
-- THE CONSULTANT'S LIST. Everything a consultant can ask, read or be prompted with is a row in a table, and today's
-- consultant reads the list instead of the edge function's own. NO GAME RULE CHANGES: nothing here is read by the engine.
--
--   * public.consultant_lookups: a row per look-up. kind 'data' is one of the nine answers of public.consultant_data;
--     kind 'quote' runs one of the game's quotes (they change nothing) for the report's airline; 'context' and 'prompts'
--     serve the playbook's topics and the ready questions to a consultant that does not get the playbook as its brief
--     (outside_only: for the door of stage 2).
--   * public.consultant_prompts: the ready questions, each with what to read first. 'review' is the opening of today's report.
--   * public.consultant_lookup(report, name, arguments): the one way in. Server only. It fences a quote to the report's
--     airline (a route or an aircraft named in the arguments must be that airline's), counts the quotes that sell
--     forward against consultant_quotes_max (G, 2) and gives a quote's refusal back as words.
--   * game.lookup_gaps(): a quote in the register with no look-up, a data look-up public.consultant_data does not
--     answer, an answer of it with no row, a quote with nothing to run. The migration refuses to apply while it lists one.
--   * public.consultant_start hands the list, the opening and the most quotes to the edge function (version 6 builds
--     Claude's tools from them; version 5 ignores them and keeps working).
-- The edge function `consultant` version 6 is deployed only after the owner's yes.

alter table public.consultant_reports add column quotes int not null default 0;   -- quotes that sell forward, run for this report

insert into public.game_params (key, num, note) values
  ('consultant_quotes_max', 2, 'Claude consultant: most quotes that sell flight weeks forward in one report (each takes up to 30 seconds) (0074)');

create table public.consultant_lookups (
  name         text primary key,
  kind         text not null check (kind in ('data', 'quote', 'context', 'prompts')),
  does         text not null,                  -- what it gives, in plain words, for the consultant ({n:key} and the like are filled in)
  fields       jsonb not null default '[]',    -- [{name, type: text | uuid | int | ints | json, optional, note}]
  call         text,                           -- a quote: the expression run; $1 is the airline, $2 the arguments
  slow         boolean not null default false, -- sells flight weeks forward: up to 30 seconds, counted against consultant_quotes_max
  outside_only boolean not null default false, -- only for a consultant that does not get the playbook as its brief (the door)
  max_chars    int not null default 40000,
  active       boolean not null default true,
  sort         int not null default 0,
  constraint consultant_lookups_call check ((kind = 'quote') = (call is not null))
);
alter table public.consultant_lookups enable row level security;
grant select on public.consultant_lookups to authenticated;
create policy read_admin on public.consultant_lookups for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

create table public.consultant_prompts (
  key    text primary key,
  title  text not null,
  ask    text not null,            -- the question, as the consultant is asked it
  reads  text[] not null,          -- the look-ups to read first
  active boolean not null default true,
  sort   int not null default 0
);
alter table public.consultant_prompts enable row level security;
grant select on public.consultant_prompts to authenticated;
create policy read_admin on public.consultant_prompts for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

insert into public.consultant_lookups (name, kind, does, fields, sort) values
('actions', 'data', 'Every lever you may recommend: what it does, costs and brings, when it acts, and the fields it needs; and what else a player can do that you may only advise on in words. Call it first.', '[]', 1),
('overview', 'data', 'The airline: cash, debt, credit line, brand, on-time, last 28 days of revenue and costs by line, load, the last 4 quarters, its fleet-wide strategies, cost per seat-km of the industry, shocks now, fuel price and the rupee.', '[]', 2),
('selling', 'data', 'How the airline sells: the price list or autopilot, overbooking and Saver closing with the evidence for each over the last four flown weeks, and for every route what its last four flown flight weeks earned of what the same seats could have earned with the market fully known, the gap by cause, travellers turned away, and any forecast set by hand.', '[]', 3),
('routes', 'data', 'Every open route of the airline, worst first: last 28 days of seats, passengers, load, turned away, revenue, flying and aircraft cost, result, average fare, its way of selling, share of the market''s seats, and each rival''s fare, round trips and seats.', '[]', 4),
('route_weeks', 'data', 'One of the airline''s routes week by week: 6 flown weeks and 8 on sale (seats, sold, fares now, turned away).', '[{"name": "route_id", "type": "uuid"}]', 5),
('chair', 'data', 'One of the airline''s routes in full over its last four flown flight weeks: seats against rivals, travellers flown, turned away and connecting, earned of what it could, and the gap by cause.', '[{"name": "route_id", "type": "uuid"}]', 6),
('fleet', 'data', 'Every aircraft: type, base, status, arrival week, age, seats, routes and round trips, block hours last week against its flying day, result last week.', '[]', 7),
('market', 'data', 'A market between two airports (IATA codes): distance, reference fare, the airlines flying it with fares and seats, and the airline''s own route studies of it.', '[{"name": "a", "type": "text"}, {"name": "b", "type": "text"}]', 8),
('ops_preview', 'data', 'What each fuel hedge, dollar hedge, maintenance strategy and operating style would cost or save this airline.', '[]', 9);

insert into public.consultant_lookups (name, kind, does, fields, call, slow, sort) values
('connection_quote', 'quote', 'A quote, as the route''s card shows it: what each connections setting would bring on one of the airline''s routes over its next four flight weeks, sold forward by the engine: money on this route and on the routes it feeds, connecting travellers, travellers turned away. Changes nothing. Takes up to 30 seconds; a report may run {n:consultant_quotes_max} quotes that sell forward.',
  '[{"name": "route_id", "type": "uuid"}]',
  'public.connection_quote($1, ($2 ->> ''route_id'')::uuid)', true, 20),
('lever_quote', 'quote', 'A quote, as the route''s card shows it: what moving autopilot''s forecast on chosen flight weeks of a route would bring. The weeks are sold forward with the forecast left and moved, once if travellers come as autopilot expects and once if they come as the moved forecast says. Changes nothing. Takes up to 30 seconds; a report may run {n:consultant_quotes_max} quotes that sell forward.',
  '[{"name": "route_id", "type": "uuid"}, {"name": "weeks", "type": "ints", "note": "flight weeks on sale, as route_weeks numbers them"}, {"name": "pct", "type": "int", "note": "the forecast moved by this many per cent, -50 to 100"}]',
  'public.lever_quote($1, ($2 ->> ''route_id'')::uuid, (select array_agg(x::int) from jsonb_array_elements_text($2 -> ''weeks'') x), ($2 ->> ''pct'')::int)', true, 21),
('rm_preview', 'quote', 'A quote, as the airline''s selling card shows it: the coming flight weeks sold forward under one to five choices side by side. Each choice is an object that may set policy (the way of selling), overbook (off, careful, standard, aggressive) and saver_days (21, 14, 7 or 3); the ways of selling are listed with set_rm_network in actions. With a route_id: that route''s next eight weeks; without: the whole airline''s next four. Changes nothing. Takes up to 30 seconds; a report may run {n:consultant_quotes_max} quotes that sell forward.',
  '[{"name": "options", "type": "json", "note": "an array of one to five choices"}, {"name": "route_id", "type": "uuid", "optional": true}]',
  'public.rm_preview($1, nullif($2 ->> ''route_id'', '''')::uuid, null, $2 -> ''options'')', true, 22),
('price_quote', 'quote', 'What an action would cost before it is taken. kind return: giving an aircraft back (aircraft_id). kind close_route: closing a route (route_id), with the refunds and compensation for flights already sold. Changes nothing.',
  '[{"name": "kind", "type": "text", "note": "return or close_route"}, {"name": "aircraft_id", "type": "uuid", "optional": true}, {"name": "route_id", "type": "uuid", "optional": true}]',
  'case when $2 ->> ''kind'' in (''return'', ''close_route'') then public.price_quote($1, $2 ->> ''kind'', coalesce(nullif($2 ->> ''aircraft_id'', ''''), nullif($2 ->> ''route_id'', ''''))::uuid, null) else jsonb_build_object(''error'', ''kind is return or close_route'') end', false, 23),
('cut_quote', 'quote', 'What a change to an aircraft''s flying would cancel from flights already sold: flights, travellers, refunds and compensation. kind rotation: the aircraft flies trips round trips a week on route_id. kind remove: it stops flying. Changes nothing.',
  '[{"name": "aircraft_id", "type": "uuid"}, {"name": "kind", "type": "text", "note": "rotation or remove"}, {"name": "route_id", "type": "uuid", "optional": true}, {"name": "trips", "type": "int", "optional": true}]',
  'case when $2 ->> ''kind'' in (''rotation'', ''remove'') then public.cut_quote($1, ($2 ->> ''aircraft_id'')::uuid, $2 ->> ''kind'', nullif($2 ->> ''route_id'', '''')::uuid, ($2 ->> ''trips'')::int) else jsonb_build_object(''error'', ''kind is rotation or remove'') end', false, 24);

insert into public.consultant_lookups (name, kind, does, fields, outside_only, sort) values
('context', 'context', 'How this game''s airline business works, in short topics. With no topic: the list of topics. With a topic''s number: its text. Read the topics that bear on the question before advising.',
  '[{"name": "topic", "type": "int", "optional": true}]', true, 30),
('prompts', 'prompts', 'Questions a consultant is often asked about an airline, each with the look-ups to read first.', '[]', true, 31);

insert into public.consultant_prompts (key, title, ask, reads, sort) values
('review', 'The whole airline this week', 'Write this week''s report for the airline.', array['actions', 'overview', 'selling', 'routes'], 1),
('route', 'A route that loses money', 'Why does this route lose money, and what should change on it?', array['actions', 'routes', 'chair', 'route_weeks', 'connection_quote'], 2),
('aircraft', 'Where the next aircraft goes', 'Where should the airline''s next aircraft fly, and is it the right size for it?', array['actions', 'fleet', 'routes', 'market', 'overview'], 3),
('cash', 'How long the cash lasts', 'How many weeks does the cash last as things stand, and what protects it?', array['actions', 'overview', 'ops_preview', 'fleet'], 4),
('hub', 'Whether the hub works', 'Do the routes through the main base feed each other, and which route would add most?', array['actions', 'routes', 'selling', 'chair', 'connection_quote'], 5);

-- the playbook cut into its numbered topics; what stands before the first is topic 0
create function game.consultant_topics() returns table (n int, title text, body text)
language sql stable set search_path to '' as $$
  select coalesce((regexp_match(s, '^## (\d+)\. '))[1]::int, 0),
         coalesce((regexp_match(s, '^## \d+\. ([^\n]*)'))[1], 'How to work'), s
    from (select pb.body from public.consultant_playbook pb where pb.active order by pb.version desc limit 1) p,
         regexp_split_to_table(p.body, E'\n+(?=## \\d+\\. )') s
$$;

-- the list as a consultant is given it
create function public.lookup_list(p_outside boolean default false) returns jsonb
language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('name', l.name, 'kind', l.kind, 'slow', l.slow, 'does', game.action_text(l.does),
                                               'fields', l.fields, 'max_chars', l.max_chars) order by l.sort), '[]'::jsonb)
    from public.consultant_lookups l where l.active and (p_outside or not l.outside_only)
$$;
revoke all on function public.lookup_list(boolean) from public, anon, authenticated;
grant execute on function public.lookup_list(boolean) to service_role;

create function public.consultant_lookup(p_report uuid, p_name text, p_args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path to '' set statement_timeout to '45s' as $$
declare
  r public.consultant_reports%rowtype; l public.consultant_lookups%rowtype; v_out jsonb; a jsonb := coalesce(p_args, '{}'::jsonb);
begin
  select * into r from public.consultant_reports where id = p_report;
  if not found then raise exception 'No such report'; end if;
  select * into l from public.consultant_lookups where name = p_name and active;
  if not found then return jsonb_build_object('error', 'Unknown look-up'); end if;
  if l.kind = 'data' then return public.consultant_data(p_report, p_name, a); end if;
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
  -- a quote. The fence: a route or an aircraft named in the arguments must be this airline's
  if a ->> 'route_id' is not null and not exists (select 1 from public.routes x where x.id::text = a ->> 'route_id' and x.airline_id = r.airline_id) then
    return jsonb_build_object('error', 'That is not one of this airline''s routes'); end if;
  if a ->> 'aircraft_id' is not null and not exists (select 1 from public.aircraft x where x.id::text = a ->> 'aircraft_id' and x.airline_id = r.airline_id) then
    return jsonb_build_object('error', 'That is not one of this airline''s aircraft'); end if;
  begin
    if l.slow then
      update public.consultant_reports set quotes = quotes + 1 where id = p_report and quotes < game.param('consultant_quotes_max')::int;
      if not found then return jsonb_build_object('error', 'No more quotes that sell forward in this report: advise from what you have'); end if;
    end if;
    execute 'select (' || l.call || ')::jsonb' using r.airline_id, a into v_out;
  exception when others then   -- a quote's own refusal comes back as words; a quote that failed is not counted
    return jsonb_build_object('error', left(sqlerrm, 200));
  end;
  return coalesce(v_out, jsonb_build_object('error', 'Nothing came back'));
end $$;
revoke all on function public.consultant_lookup(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.consultant_lookup(uuid, text, jsonb) to service_role;

create function game.lookup_gaps() returns table (name text, why text)
language sql stable set search_path to '' as $$
  select a.fn, 'a quote in the register with no look-up' from public.player_actions a
   where a.why_not like 'a quote:%'
     and not exists (select 1 from public.consultant_lookups l where l.name = a.fn and l.kind = 'quote' and l.active)
  union all
  select l.name, 'a data look-up that consultant_data does not answer' from public.consultant_lookups l
   where l.kind = 'data'
     and position('p_tool = ''' || l.name || '''' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = 'public.consultant_data(uuid, text, jsonb)'::regprocedure)) = 0
  union all
  select x.m[1], 'consultant_data answers it but the list has no row'
    from (select regexp_matches(p.prosrc, 'p_tool = ''(\w+)''', 'g') as m from pg_catalog.pg_proc p where p.oid = 'public.consultant_data(uuid, text, jsonb)'::regprocedure) x
   where not exists (select 1 from public.consultant_lookups l where l.name = x.m[1] and l.kind = 'data')
$$;

-- public.consultant_start
CREATE OR REPLACE FUNCTION public.consultant_start(p_airline uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype; s jsonb; v_fee numeric; v_id uuid; pb public.consultant_playbook%rowtype;
begin
  rw := game.actor(p_airline, false);          -- a paused world may ask too; setup and ended are refused by the status
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  perform pg_advisory_xact_lock(hashtext('consultant:' || p_airline::text));
  -- a report still 'working' after 10 minutes never finished (the edge function stops at 150 seconds): fee back
  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')
     from public.consultant_reports x where x.airline_id = p_airline and x.status = 'working' and x.created_at < now() - interval '10 minutes';
  s := public.consultant_status(p_airline);
  if (s ->> 'busy')::boolean then raise exception 'A report for this airline is already being written'; end if;
  if not (s ->> 'can_ask')::boolean then raise exception '%', s ->> 'reason'; end if;
  select * into pb from public.consultant_playbook where active order by version desc limit 1;
  if not found then raise exception 'The consultant has no playbook yet'; end if;
  v_fee := (s ->> 'fee_inr')::numeric;
  if v_fee > 0 then perform game.book(p_airline, rw.game_day + 1, -v_fee, 'consultant', 'Claude consultant report', -v_fee); end if;
  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook)
  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, pb.model, pb.version) returning id into v_id;
  return jsonb_build_object('report_id', v_id, 'fee_inr', v_fee, 'model', pb.model, 'playbook', pb.body,
                            'actions', public.action_list(true),   -- 0065: what the consultant may recommend (the register)
                            -- 0074: what it may ask (the list), how its report opens and how many quotes may sell forward
                            'lookups', public.lookup_list(false),
                            'opening', (select jsonb_build_object('ask', q.ask, 'read_first', to_jsonb(q.reads)) from public.consultant_prompts q where q.key = 'review' and q.active),
                            'max_quotes', game.param('consultant_quotes_max'),
                            'max_turns', game.param('consultant_max_turns'),
                            'usd_mtok', jsonb_build_object('in', game.param('consultant_usd_mtok_in'),
                                                           'cache_write', game.param('consultant_usd_mtok_cache_write'),
                                                           'cache_read', game.param('consultant_usd_mtok_cache_read'),
                                                           'out', game.param('consultant_usd_mtok_out')));
end $function$;

-- ---------- the playbook: it can run the quotes ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model,
       replace(p.body, ' You cannot run the card''s quote (See what each brings): tell the player to press it before choosing, and tag advice given without it Likely at most.',
                       ' Run the card''s quote yourself (look-up connection_quote) before recommending a setting.')
  || E'\n\n## 17. Quotes: try a choice before you recommend it\n\n'
  || 'Some look-ups are quotes: connection_quote, lever_quote, rm_preview, price_quote and cut_quote. A quote works out what a choice would bring or cost and changes nothing; it is what the player''s own card shows before a choice is saved. The first three sell flight weeks forward and take up to 30 seconds each, and a report may run only a few of them (the look-up says when none are left): keep them for the one or two settings you are about to recommend. Quote the figures in the action''s effect. An effect read off a quote may be tagged Certain about what the quote showed; what will really happen stays Likely, because a quote sells to the travellers autopilot expects. A setting recommended without its quote is Likely at most.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
end $$;
