# Migration 0081: each firm's knowledge bank (spec 25.9; consultant firms, step 4 of 5).
# Build: python3 -I tools/fnpatch.py tools/patches/0081_firm_knowledge.py supabase/migrations/0081_firm_knowledge.sql
# (delete the migration file first: fnpatch reads each function's current definition from the migrations as they stand).

HEAD = r"""-- Migration 0081 (spec 25.9; the consultant firms, step 4 of 5; the design is the Project doc
-- airline-game/CONSULTANT-FIRMS.md, "Each firm's knowledge and data bank", decided with the owner 15 Dec 2026: "firms
-- that learn from every airline they serve", "a firm growing strong where it works a lot is specialisation"; his
-- "Next" of 15 Dec, 19:58 IST): EACH FIRM'S KNOWLEDGE BANK. No game rule changes: nothing here is read by the engine.
--   * public.firm_cases (admins read): every action a firm advised in a finished report under a hire is a case card:
--     the area, what it advised (route and aircraft ids left out), where (region, domestic or international, the
--     client's size, never shown as a figure, the quarter of the year), and what came of it. A case is TAKEN when the airline ran
--     that action within firm_case_take_days (G, 28) of the report (from the activity log). Its RESULT: the change in
--     the client's operating margin, from the 28 days before it was taken to the 28 days after (4 weeks) and to days 64
--     to 91 after (13 weeks), less the same change for the world's middle airline, in rupees at the client's revenue
--     after. Worked when the 13-week result is above zero. game.case_view works it out; game.firm_review keeps it
--     once known (the activity log is pruned after 90 days).
--   * public.firm_notes (admins read): what a firm saw of each city pair its client flew, from the client's own flown
--     flight weeks (the last firm_note_weeks, G, 13): seats filled, fare paid against the reference fare, the share
--     connecting. Written when a report finishes; never a week not yet flown.
--   * The look-up casebook (in-game consultant only, never the door): the firm's closest judged cases in the client's
--     region (anonymous; the client's own marked as its own), what usually works by action, and market notes on the
--     client's city pairs from OTHER worlds only (another airline's private figures never reach a rival in its own
--     world). It is offered, and read first, only when the firm has something to show. Independent has none: the
--     player's own AI keeps its own notes.
--   * The scorecard (public, on the hire card): reports written, cases judged, how many worked, the average result.
--   * consultant_lookups.inside_only: a look-up the door never offers (lookup_list, door_call).
-- Edge functions unchanged.

insert into public.game_params (key, num, note) values
('firm_case_take_days', 28, 'A firm''s case counts as taken when the airline runs the advised action within this many days of the report (0081)'),
('firm_case_window', 28, 'A case''s result: the days before it was taken and the first window after, each this long (0081)'),
('firm_case_late_from', 63, 'A case''s 13-week result is the window from this many days after it was taken ... (0081)'),
('firm_case_late_to', 91, '... to this many days after (0081)'),
('firm_casebook_cases', 6, 'The casebook: the closest judged cases a report is shown (0081)'),
('firm_casebook_notes', 8, 'The casebook: market notes a report is shown at most (0081)'),
('firm_note_weeks', 13, 'A market note: the client''s last this many flown flight weeks (0081)')
on conflict (key) do nothing;

alter table public.consultant_lookups add column inside_only boolean not null default false;   -- never through the door

create table public.firm_cases (
  id          uuid primary key default gen_random_uuid(),
  firm        text not null references public.consultant_firms (key),
  world_id    uuid not null references public.worlds (id) on delete cascade,
  region      text not null,
  airline_id  uuid not null references public.airlines (id) on delete cascade,   -- never shown to another client
  report_id   uuid not null references public.consultant_reports (id) on delete cascade,
  area        text not null,                 -- an area's key, or 'whole'
  fn          text not null,                 -- the register's action
  title       text not null,
  did         text not null,                 -- the action and its settings, without ids
  route_kind  text,                          -- domestic, international, or none
  made_day    int not null,
  revenue_28d numeric not null,
  season      int not null,                  -- quarter of the game year, 1 to 4
  taken_day   int,                           -- kept by game.firm_review once known
  result_4w   numeric,
  result_13w  numeric,
  done        boolean not null default false -- nothing more to learn: judged at 13 weeks, or not taken
);
create index firm_cases_firm on public.firm_cases (firm, region);
alter table public.firm_cases enable row level security;
revoke all on public.firm_cases from anon, authenticated;
grant select on public.firm_cases to authenticated;
create policy read_admin on public.firm_cases for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

create table public.firm_notes (
  firm       text not null references public.consultant_firms (key),
  region     text not null,
  world_id   uuid not null references public.worlds (id) on delete cascade,
  airline_id uuid not null references public.airlines (id) on delete cascade,
  a          text not null, b text not null,   -- the city pair, in order
  made_day   int not null,
  weeks      int not null,
  load       numeric,                          -- travellers flown over seats flown
  fare_ratio numeric,                          -- fare paid over the reference fare at the world's fare level
  cx_share   numeric,                          -- connecting travellers over all booked
  primary key (firm, world_id, airline_id, a, b)
);
alter table public.firm_notes enable row level security;
revoke all on public.firm_notes from anon, authenticated;
grant select on public.firm_notes to authenticated;
create policy read_admin on public.firm_notes for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- an action as a case card says it: its name and settings, without ids (a route or an aircraft) or flight weeks
create function game.case_did(a jsonb) returns text
language sql immutable set search_path to '' as $$
  select (a ->> 'fn') || coalesce(': ' || (select string_agg(e.key || ' ' || e.value, ', ' order by e.key)
                                             from jsonb_each_text(coalesce(a -> 'args', '{}'::jsonb)) e
                                            where e.value !~* '^[0-9a-f]{8}-[0-9a-f]{4}-' and e.key <> 'weeks'), '')
$$;

-- An airline's operating margin change against the world's middle airline, in rupees at its revenue after: the window
-- (t + a, t + b] against the firm_case_window days up to t; the middle is the median change of the world's other airlines.
create function game.case_result(p_airline uuid, p_world uuid, p_t int, p_a int, p_b int) returns numeric
language sql stable set search_path to '' as $$
  with n as (select game.param('firm_case_window')::int as d),
  m as (
    select dd.airline_id,
           sum(case when dd.game_day <= p_t then dd.rev end) as rev0, sum(case when dd.game_day <= p_t then dd.op end) as op0,
           sum(case when dd.game_day > p_t + p_a then dd.rev end) as rev1, sum(case when dd.game_day > p_t + p_a then dd.op end) as op1
      from (select d.airline_id, d.game_day, d.rev_ticket + d.rev_anc as rev,
                   d.rev_ticket + d.rev_anc - (d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent + d.c_slots + d.c_dist + d.c_marketing
                                               + d.c_overhead + d.c_other + d.c_depr + d.c_insurance) as op
              from public.airline_daily d join public.airlines al on al.id = d.airline_id, n
             where al.world_id = p_world and d.game_day > p_t - n.d and d.game_day <= p_t + p_b
               and (d.game_day <= p_t or d.game_day > p_t + p_a)) dd
     group by dd.airline_id),
  g as (select airline_id, op1 / rev1 - op0 / rev0 as dm, rev1 from m where rev0 > 0 and rev1 > 0)
  select ((select dm from g where airline_id = p_airline)
          - (select percentile_cont(0.5) within group (order by dm) from g where airline_id <> p_airline)) * (select rev1 from g where airline_id = p_airline)
$$;

-- A case as it stands now: when it was taken, its results so far and its verdict
create function game.case_view(c public.firm_cases) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare v_day int; v_t int := c.taken_day; v_r4 numeric := c.result_4w; v_r13 numeric := c.result_13w;
        v_take int := game.param('firm_case_take_days')::int; v_win int := game.param('firm_case_window')::int;
        v_lf int := game.param('firm_case_late_from')::int; v_lt int := game.param('firm_case_late_to')::int;
begin
  select game_day into v_day from public.worlds where id = c.world_id;
  if v_t is null and not c.done then
    select min(l.game_day) into v_t from public.activity_log l
     where l.airline_id = c.airline_id and l.action = 'public.' || c.fn and l.game_day between c.made_day - 1 and c.made_day + v_take;   -- the report's own day counts
  end if;
  if v_t is not null then
    if v_r4 is null and v_day >= v_t + v_win then v_r4 := game.case_result(c.airline_id, c.world_id, v_t, 0, v_win); end if;
    if v_r13 is null and v_day >= v_t + v_lt then v_r13 := game.case_result(c.airline_id, c.world_id, v_t, v_lf, v_lt); end if;
  end if;
  return jsonb_build_object('taken_day', v_t, 'after_4_weeks_inr', round(v_r4), 'after_13_weeks_inr', round(v_r13),
    'verdict', case when v_r13 is not null then case when v_r13 > 0 then 'worked' else 'failed' end
                    when v_r4 is not null then case when v_r4 > 0 then 'ahead after 4 weeks' else 'behind after 4 weeks' end
                    when v_t is not null then 'taken, too soon to tell'
                    when v_day > c.made_day + v_take then 'not taken'
                    else 'waiting to be taken' end);
end $$;

-- a firm's open cases kept as far as they are known (taken, results), and closed when nothing more will come
create function game.firm_review(p_firm text) returns void
language plpgsql security definer set search_path to '' as $$
begin
  update public.firm_cases c set
      taken_day = coalesce(c.taken_day, (x.v ->> 'taken_day')::int),
      result_4w = coalesce(c.result_4w, (x.v ->> 'after_4_weeks_inr')::numeric),
      result_13w = coalesce(c.result_13w, (x.v ->> 'after_13_weeks_inr')::numeric),
      done = (x.v ->> 'verdict') in ('worked', 'failed', 'not taken')
    from (select c2.id, game.case_view(c2) as v from public.firm_cases c2 where c2.firm = p_firm and not c2.done) x
   where x.id = c.id;
end $$;
revoke all on function game.firm_review(text) from public, anon, authenticated;

-- What a finished report under a hire teaches its firm: a case card for each action it advised, and a market note for
-- each city pair the client flies (its own flown weeks)
create function game.firm_learn(p_report uuid) returns void
language plpgsql security definer set search_path to '' as $$
declare r public.consultant_reports%rowtype; v_area text; v_region text; v_rev numeric; v_wk int;
begin
  select * into r from public.consultant_reports where id = p_report;
  if r.firm is null or r.firm = 'independent' or r.report is null or r.status <> 'done' then return; end if;
  select coalesce(h.area, 'whole') into v_area from public.consultant_hires h where h.id = r.hire_id;
  v_region := game.world_region(r.world_id);
  v_rev := game.revenue_28d(r.airline_id);
  insert into public.firm_cases (firm, world_id, region, airline_id, report_id, area, fn, title, did, route_kind, made_day, revenue_28d, season)
  select r.firm, r.world_id, v_region, r.airline_id, r.id, coalesce(v_area, 'whole'), x.act ->> 'fn', left(coalesce(x.act ->> 'title', x.act ->> 'fn'), 120),
         game.case_did(x.act),
         (select case when m.intl then 'international' else 'domestic' end
            from public.routes ro join public.markets m on m.a = least(ro.origin, ro.dest) and m.b = greatest(ro.origin, ro.dest)
           where ro.id::text in (select e.value from jsonb_each_text(coalesce(x.act -> 'args', '{}'::jsonb)) e) limit 1),
         r.game_day, round(v_rev), ((r.game_day % 364) / 91) + 1
    from jsonb_array_elements(coalesce(r.report -> 'actions', '[]'::jsonb)) as x (act)
   where x.act ->> 'fn' is not null;
  select game.week_of(w.game_day) into v_wk from public.worlds w where w.id = r.world_id;
  insert into public.firm_notes (firm, region, world_id, airline_id, a, b, made_day, weeks, load, fare_ratio, cx_share)
  select r.firm, v_region, r.world_id, r.airline_id, x.a, x.b, r.game_day, x.weeks, x.load, x.fare_ratio, x.cx_share
    from (select least(ro.origin, ro.dest) as a, greatest(ro.origin, ro.dest) as b, count(distinct rw.week)::int as weeks,
                 sum(rw.flown_e + rw.flown_b) / nullif(sum(rw.seats_e + rw.seats_b), 0) as load,
                 (sum(rw.rev_flown_e + rw.rev_flown_b) / nullif(sum(rw.flown_e + rw.flown_b), 0)) / nullif(max(m.ref_fare) * max(w.fare_index), 0) as fare_ratio,
                 least(1, sum(rw.bk_cx + rw.bk_cxb) / nullif(sum(rw.bk_be + rw.bk_l + rw.bk_u + rw.bk_b), 0)) as cx_share
            from public.routes ro join public.route_weeks rw on rw.route_id = ro.id
            join public.markets m on m.a = least(ro.origin, ro.dest) and m.b = greatest(ro.origin, ro.dest)
            join public.worlds w on w.id = ro.world_id
           where ro.airline_id = r.airline_id and ro.status = 'open'
             and rw.week < v_wk and rw.week >= v_wk - game.param('firm_note_weeks')::int and rw.seats_e + rw.seats_b > 0
           group by 1, 2) x
  on conflict (firm, world_id, airline_id, a, b) do update set
    made_day = excluded.made_day, weeks = excluded.weeks, load = excluded.load, fare_ratio = excluded.fare_ratio, cx_share = excluded.cx_share;
end $$;
revoke all on function game.firm_learn(uuid) from public, anon, authenticated;

-- A firm's scorecard: reports written, cases judged at 13 weeks, how many worked and their average result
create function game.firm_score(p_firm text) returns jsonb
language sql stable security definer set search_path to '' as $$
  with v as (select c.area, game.case_view(c) as v from public.firm_cases c where c.firm = p_firm),
  j as (select (v ->> 'after_13_weeks_inr')::numeric as r from v where v ->> 'after_13_weeks_inr' is not null)
  select jsonb_build_object(
    'reports', (select count(*) from public.consultant_reports r where r.firm = p_firm and r.status = 'done'),
    'cases', (select count(*) from v), 'taken', (select count(*) from v where v ->> 'taken_day' is not null),
    'judged', (select count(*) from j), 'worked', (select count(*) from j where r > 0),
    'average_inr', (select round(avg(r)) from j))
$$;

-- The casebook for one report: the firm's closest judged cases in the client's region, what usually works by action,
-- and market notes on the client's city pairs from other worlds only
create function game.firm_casebook(p_firm text, p_airline uuid, p_area text) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare al public.airlines%rowtype; v_region text; v_rev numeric; v_season int; v_cases jsonb; v_works jsonb; v_notes jsonb;
begin
  select * into al from public.airlines where id = p_airline;
  v_region := game.world_region(al.world_id);
  v_rev := greatest(1, game.revenue_28d(p_airline));
  select ((w.game_day % 364) / 91) + 1 into v_season from public.worlds w where w.id = al.world_id;
  with c as (
    select x.*, game.case_view(x) as v from public.firm_cases x where x.firm = p_firm and x.region = v_region),
  j as (select * from c where c.v ->> 'after_4_weeks_inr' is not null)
  select coalesce(jsonb_agg(jsonb_build_object('area', j.area, 'did', j.did, 'title', j.title,
           'where', concat_ws(' · ', coalesce(j.route_kind, 'airline-wide'),
                              case when j.revenue_28d > v_rev * 1.5 then 'a larger airline' when j.revenue_28d < v_rev / 1.5 then 'a smaller airline'
                                   else 'about this airline''s size' end, 'quarter ' || j.season || ' of the year'),   -- never its revenue: it could name it
           'yours', j.airline_id = p_airline,
           'after_4_weeks_inr', (j.v ->> 'after_4_weeks_inr')::numeric, 'after_13_weeks_inr', (j.v ->> 'after_13_weeks_inr')::numeric,
           'verdict', j.v ->> 'verdict')
         order by (case when j.area = coalesce(p_area, 'whole') then 3 else 0 end + case when j.season = v_season then 1 else 0 end
                   - abs(ln(greatest(j.revenue_28d, 1) / v_rev))) desc,
                  abs(coalesce((j.v ->> 'after_13_weeks_inr')::numeric, (j.v ->> 'after_4_weeks_inr')::numeric)) desc), '[]'::jsonb)
    into v_cases
    from (select * from j order by (case when j.area = coalesce(p_area, 'whole') then 3 else 0 end + case when j.season = v_season then 1 else 0 end
                                    - abs(ln(greatest(j.revenue_28d, 1) / v_rev))) desc
          limit game.param('firm_casebook_cases')::int) j;
  with c as (select x.fn, game.case_view(x) as v from public.firm_cases x where x.firm = p_firm and x.region = v_region),
  j as (select fn, (v ->> 'after_13_weeks_inr')::numeric as r from c where v ->> 'after_13_weeks_inr' is not null)
  select coalesce(jsonb_agg(jsonb_build_object('action', fn, 'judged', n, 'worked', w, 'average_inr', a) order by a desc), '[]'::jsonb) into v_works
    from (select fn, count(*) n, count(*) filter (where r > 0) w, round(avg(r)) a from j group by fn) z;
  select coalesce(jsonb_agg(jsonb_build_object('pair', z.a || '-' || z.b, 'weeks_seen', z.weeks, 'worlds', z.worlds,
           'seats_filled_pct', round(100 * z.load), 'fare_paid_vs_reference', round(z.fare_ratio, 2), 'connecting_pct', round(100 * z.cx)) order by z.weeks desc), '[]'::jsonb)
    into v_notes
    from (select n.a, n.b, sum(n.weeks)::int as weeks, count(distinct n.world_id) as worlds,
                 sum(n.load * n.weeks) / nullif(sum(n.weeks), 0) as load, sum(n.fare_ratio * n.weeks) / nullif(sum(n.weeks), 0) as fare_ratio,
                 sum(n.cx_share * n.weeks) / nullif(sum(n.weeks), 0) as cx
            from public.firm_notes n
           where n.firm = p_firm and n.region = v_region and n.world_id <> al.world_id
             and (n.a, n.b) in (select least(ro.origin, ro.dest), greatest(ro.origin, ro.dest) from public.routes ro where ro.airline_id = p_airline and ro.status = 'open')
           group by n.a, n.b order by sum(n.weeks) desc limit game.param('firm_casebook_notes')::int) z;
  return jsonb_build_object('firm', (select f.name from public.consultant_firms f where f.key = p_firm),
    'how_judged', 'A case is an action this firm advised, taken within ' || game.param('firm_case_take_days')::int || ' days. Its result: the change in the client''s operating margin from the 4 weeks before to the 4 weeks after (and weeks 10 to 13 after), less the same change for the world''s middle airline, in rupees at the client''s revenue. Other clients are never named. Market notes come from other worlds only, from flown weeks.',
    'cases', v_cases, 'what_usually_works', v_works, 'market_notes', v_notes);
end $$;
revoke all on function game.firm_casebook(text, uuid, text) from public, anon, authenticated;

-- the look-up (in-game only)
insert into public.consultant_lookups (name, kind, does, fields, inside_only, sort) values
('casebook', 'data', 'Your firm''s own experience: its closest past cases in this region (what it advised, whether the airline took it, and the result after 4 and 13 weeks against the world''s middle airline), what usually works by action, and market notes on this airline''s city pairs from other worlds. Read it before advising.', '[]', true, 1);
"""

PATCHES = [
    ('public.lookup_list', [
        ("    from public.consultant_lookups l where l.active and (p_outside or not l.outside_only)\n",
         "    from public.consultant_lookups l where l.active and (p_outside or not l.outside_only)\n"
         "     and not (p_outside and l.inside_only)   -- 0081: never offered through the door\n"),
    ]),
    ('public.door_call', [
        ("  select * into l from public.consultant_lookups where name = p_name and active;\n",
         "  select * into l from public.consultant_lookups where name = p_name and active and not inside_only;   -- 0081\n"),
    ]),
    ('public.consultant_data', [
        ("  else\n    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);\n",
         "  -- 0081: the firm's casebook, for a report under a hire\n"
         "  elsif p_tool = 'casebook' then\n"
         "    if r.firm is null or r.firm = 'independent' then return jsonb_build_object('none', 'This report has no firm, so no casebook'); end if;\n"
         "    v_out := game.firm_casebook(r.firm, v_a, (select h.area from public.consultant_hires h where h.id = r.hire_id));\n"
         "\n"
         "  else\n    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);\n"),
    ]),
    ('public.consultant_finish', [
        ("  if not p_ok and r.hire_id is not null then   -- 0080: a report under a hire that could not be written goes back to it\n",
         "  if p_ok and r.firm is not null and r.firm <> 'independent' then   -- 0081: what the report teaches its firm\n"
         "    perform game.firm_learn(p_report);\n"
         "    perform game.firm_review(r.firm);\n"
         "  end if;\n"
         "  if not p_ok and r.hire_id is not null then   -- 0080: a report under a hire that could not be written goes back to it\n"),
    ]),
    ('public.consultant_start', [
        ("        h public.consultant_hires%rowtype; ar public.consultant_areas%rowtype; v_firm text;   -- 0080\n",
         "        h public.consultant_hires%rowtype; ar public.consultant_areas%rowtype; v_firm text;   -- 0080\n"
         "        v_book boolean := false;   -- 0081: the firm has a casebook to show\n"),
        ("  if h.id is not null then update public.consultant_hires set used = used + 1 where id = h.id; end if;\n",
         "  if h.id is not null then update public.consultant_hires set used = used + 1 where id = h.id; end if;\n"
         "  -- 0081: the firm reviews its open cases, and its casebook is offered (and read first) only when it has something\n"
         "  if v_firm is not null and v_firm <> 'independent' then\n"
         "    perform game.firm_review(v_firm);\n"
         "    v_book := (select jsonb_array_length(b -> 'cases') + jsonb_array_length(b -> 'market_notes') > 0\n"
         "                 from game.firm_casebook(v_firm, p_airline, h.area) b);\n"
         "  end if;\n"),
        ("                            'lookups', public.lookup_list(false),\n",
         "                            'lookups', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(public.lookup_list(false)) x\n"
         "                                         where x ->> 'name' <> 'casebook' or v_book),   -- 0081\n"),
        ("                                                                  'read_first', to_jsonb(coalesce(ar.read_first, q.reads)))\n",
         "                                                                  'read_first', to_jsonb(coalesce(ar.read_first, q.reads)\n"
         "                                                                                         || case when v_book then array['casebook'] else array[]::text[] end))\n"),
    ]),
    ('public.firm_offer', [
        ("        'mult', game.firm_mult(rw.id, f.key),\n",
         "        'mult', game.firm_mult(rw.id, f.key),\n"
         "        'score', case when f.band is not null then game.firm_score(f.key) end,   -- 0081: its record, every world\n"),
    ]),
    ('public.admin_firms', [
        ("        'ai_usd', (select round(coalesce(sum(r.cost_usd), 0), 4) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key))\n",
         "        'ai_usd', (select round(coalesce(sum(r.cost_usd), 0), 4) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key),\n"
         "        'score', game.firm_score(f.key),   -- 0081: every world\n"
         "        'notes', (select count(*) from public.firm_notes n where n.firm = f.key))\n"),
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
