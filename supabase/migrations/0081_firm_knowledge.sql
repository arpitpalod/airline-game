-- Migration 0081 (spec 25.9; the consultant firms, step 4 of 5; the design is the Project doc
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

-- public.lookup_list
CREATE OR REPLACE FUNCTION public.lookup_list(p_outside boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('name', l.name, 'kind', l.kind, 'slow', l.slow, 'does', game.action_text(l.does),
                                               'fields', l.fields, 'max_chars', l.max_chars) order by l.sort), '[]'::jsonb)
    from public.consultant_lookups l where l.active and (p_outside or not l.outside_only)
     and not (p_outside and l.inside_only)   -- 0081: never offered through the door
$function$;

-- public.door_call
CREATE OR REPLACE FUNCTION public.door_call(p_key text, p_name text, p_args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '45s'
AS $function$
declare
  p public.consultant_passes%rowtype; l public.consultant_lookups%rowtype; a jsonb := coalesce(p_args, '{}'::jsonb);
  v_out jsonb; v_no text; v_detail text; v_t timestamptz := clock_timestamp(); v_day date := (now() at time zone 'utc')::date;
begin
  p := game.door_pass(p_key);
  update public.consultant_passes c set day = v_day, day_calls = 0, day_quotes = 0 where c.id = p.id and c.day is distinct from v_day;
  select * into l from public.consultant_lookups where name = p_name and active and not inside_only;   -- 0081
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
end $function$;

-- public.consultant_data
CREATE OR REPLACE FUNCTION public.consultant_data(p_report uuid, p_tool text, p_args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r public.consultant_reports%rowtype; w public.worlds%rowtype; v_a uuid; v_d int; v_out jsonb; v_route uuid;
begin
  select * into r from public.consultant_reports where id = p_report;
  if not found then   -- 0075: asked through the door, by a pass
    select c.airline_id, c.world_id into r.airline_id, r.world_id from public.consultant_passes c where c.id = p_report;
    if not found then raise exception 'No such report'; end if;
  end if;
  select * into w from public.worlds where id = r.world_id;
  v_a := r.airline_id; v_d := w.game_day;

  if p_tool = 'overview' then
    select jsonb_build_object(
      'airline_code', al.code, 'game_week', game.week_of(v_d + 1), 'first_flight_week', game.week_of(al.first_flight_day),
      'cash_inr', round(f.cash_inr), 'debt_inr', round(f.debt_inr), 'credit_line_inr', round(f.credit_limit_inr),
      'credit_line_cut_from_inr', f.credit_cut_from, 'weeks_below_zero_cash', round(f.insolvent_days / 7.0, 1),
      'brand', round(al.brand, 1), 'brand_heading_to', round(least(100, greatest(0, al.brand_target)), 1),   -- 0047
      'on_time', round(al.otp, 3), 'marketing_inr_day', al.marketing_inr_day,
      'advance_sales_inr', (select round(advance_inr) from public.airline_weeks where airline_id = v_a order by week desc limit 1),
      -- 0033: the world's region rules that price actions
      'world_rules', jsonb_build_object('currency', (select rg.currency from public.regions rg where rg.key = game.world_region(w.id)),
          'to_local', (select rg.price_level / rg.unit_inr from public.regions rg where rg.key = game.world_region(w.id)),
          'cancel_notice_days', game.wparam(w.id, 'cancel_notice_days'),
          'cancel_compensation_inr_by_band', jsonb_build_array(game.wparam(w.id, 'cancel_comp_1_inr'), game.wparam(w.id, 'cancel_comp_2_inr'), game.wparam(w.id, 'cancel_comp_3_inr')),
          'cancel_band_km', jsonb_build_array(game.wparam(w.id, 'cancel_km_1'), game.wparam(w.id, 'cancel_km_2')),
          'cancel_cap_fare_mult', game.wparam(w.id, 'cancel_cap_fare_mult'), 'cancel_fare_share', game.wparam(w.id, 'cancel_fare_share'),
          'denied_boarding_inr', game.wparam(w.id, 'denied_comp_inr'), 'denied_fare_mult', game.wparam(w.id, 'denied_fare_mult'),
          'tax_rate', game.wparam(w.id, 'tax_rate'), 'cash_interest_year', game.wparam(w.id, 'cash_interest_year'),
          'tax_losses_carried_inr', round(f.tax_loss_inr), 'route_launch_inr', game.param('route_launch_inr'),
          'lease_break_months', game.param('lease_break_months'), 'wet_min_weeks', game.param('wet_min_weeks')),
      'last_28_days', (select jsonb_build_object(
          'revenue_tickets', round(sum(rev_ticket)), 'revenue_extras', round(sum(rev_anc)),
          'fuel', round(sum(c_fuel)), 'crew', round(sum(c_crew)), 'maintenance', round(sum(c_maint)), 'airports', round(sum(c_airport)),
          'aircraft_rent', round(sum(c_rent)), 'depreciation', round(sum(c_depr)), 'slots', round(sum(c_slots)),
          'sales_and_service', round(sum(c_dist)), 'marketing', round(sum(c_marketing)), 'head_office_and_bases', round(sum(c_overhead)),
          'interest', round(sum(c_interest)), 'other', round(sum(c_other - c_comp - c_delay)),
          -- 0047: delays and missed connections (meals, hotels, refunds, compensation, crew overtime)
          'delays_and_missed_connections', round(sum(c_delay)), 'late_flights', round(sum(late_flights)),
          'flights_over_3_hours_late', round(sum(long_delays), 1), 'missed_connections', round(sum(missed_cx)),
          -- 0033: insurance, compensation for cancelled flights, interest earned on cash, tax
          'insurance', round(sum(c_insurance)), 'cancellation_compensation', round(sum(c_comp)),
          'interest_earned_on_cash', round(sum(i_cash)), 'tax', round(sum(c_tax)),
          'operating_profit', round(sum(rev_ticket + rev_anc - c_fuel - c_crew - c_maint - c_airport - c_rent - c_slots - c_dist
                                        - c_marketing - c_overhead - c_other - c_depr - c_insurance)),
          'passengers', sum(pax), 'load_factor', round(sum(rpk) / nullif(sum(ask), 0), 3),
          -- 0049: the airline measures, per seat-km and passenger-km
          'ask', round(sum(ask)), 'rpk', round(sum(rpk)),
          'rask', round(sum(rev_ticket + rev_anc) / nullif(sum(ask), 0), 3),
          'cask', round(sum(c_fuel + c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead + c_other
                            + c_depr + c_insurance) / nullif(sum(ask), 0), 3),
          'cask_ex_fuel', round(sum(c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead + c_other
                                    + c_depr + c_insurance) / nullif(sum(ask), 0), 3),
          'yield', round(sum(rev_ticket) / nullif(sum(rpk), 0), 3),
          'flights', round(sum(flights)), 'cancelled', round(sum(cancelled), 1), 'groundings', sum(groundings),   -- 0049: rounded
          'currency_effect_inr', round(sum(fx_effect_inr)), 'fuel_hedge_saved_inr', round(sum(hedge_inr)))
        from public.airline_daily where airline_id = v_a and game_day > v_d - 28),
      -- 0049: the airline's own figure beside the industry's (it had only the industry's), over the benchmark's days
      'cost_per_seat_km_vs_industry', (select jsonb_object_agg(b.line, jsonb_build_object('industry_median', round(b.median_inr_ask, 3), 'yours', round(y.v, 3)))
        from public.cost_benchmarks b
        left join (select x.line, x.v / nullif(p.ask, 0) as v
                     from (select sum(ask) as ask, sum(c_fuel) as fuel, sum(c_rent + c_depr + c_insurance) as aircraft, sum(c_maint) as maint,
                                  sum(c_crew) as crew, sum(c_airport + c_slots) as airports, sum(c_dist + c_marketing) as sales, sum(c_overhead) as office
                             from public.airline_daily where airline_id = v_a and game_day > v_d - game.param('benchmark_days')) p
                    cross join lateral (values ('fuel', p.fuel), ('aircraft', p.aircraft), ('maintenance', p.maint), ('crew', p.crew),
                                               ('airports', p.airports), ('sales', p.sales), ('office', p.office)) x(line, v)) y on y.line = b.line
       where b.world_id = w.id and b.week = (select max(week) from public.cost_benchmarks where world_id = w.id)),
      'ask_last_28_days', (select sum(ask) from public.airline_daily where airline_id = v_a and game_day > v_d - 28),
      'quarters', (select jsonb_agg(jsonb_build_object('quarter', q.quarter, 'revenue', round(q.revenue), 'operating_profit', round(q.op_profit),
                                                       'tax', round(q.tax_inr), 'load_factor', q.load_factor, 'rank', q.rank,
                                                       'ask', round(q.ask), 'rpk', round(q.rpk)) order by q.quarter desc)   -- 0049
        from (select * from public.quarterly_reports where airline_id = v_a order by quarter desc limit 4) q),
      'strategies', (select jsonb_build_object('fuel_hedge', o.hedge_share, 'dollar_hedge', o.usd_hedge_share,
                                               'maintenance', o.maint_plan, 'operating_style', o.op_style)
        from public.airline_ops o where o.airline_id = v_a),
      'fleet', (select jsonb_object_agg(s, n) from (select status s, count(*) n from public.aircraft where airline_id = v_a group by 1) x),
      'shocks_now', (select jsonb_agg(jsonb_build_object('kind', e.kind, 'until_week', case when e.ends_day is not null then game.week_of(e.ends_day) end,   -- 0049: none for a lasting change
                                                         'details', e.payload))
        from public.events e where e.world_id = w.id and e.starts_day <= v_d + 1 and coalesce(e.ends_day, v_d + 1) >= v_d + 1),
      'rupee_per_dollar', round(w.fx_inr_usd, 2), 'fuel_inr_kg', round(w.fuel_inr_kg, 1),
      'market_hints', game.gem_hints(w.id, v_a, game.week_of(v_d + 1)))   -- 0041: rumours of gems
      into v_out
      from public.airlines al join public.airline_finance f on f.airline_id = al.id where al.id = v_a;

  elsif p_tool = 'routes' then
    select jsonb_agg(x order by (x ->> 'operating_result_28d')::numeric) into v_out from (
      select jsonb_build_object(
        'route_id', rt.id, 'from', rt.origin, 'to', rt.dest, 'km', m.km, 'international', m.intl,
        'opened_week', game.week_of(rt.opened_day), 'reference_fare', round(m.ref_fare),
        'way_of_selling', pl.strategy, 'sells_where', pl.sell_where,
        'round_trips_a_week', (select coalesce(sum(weekly_trips), 0) from public.rotations where route_id = rt.id),
        'aircraft', (select count(*) from public.rotations where route_id = rt.id),
        'seats_28d', d.seats, 'passengers_28d', d.pax, 'load_factor_28d', round(d.pax::numeric / nullif(d.seats, 0), 3),   -- 0049: was whole-number division (always 0)
        'turned_away_28d', d.spill, 'revenue_28d', round(d.rev), 'flying_cost_28d', round(d.var), 'aircraft_cost_28d', round(d.ac),
        'operating_result_28d', round(coalesce(d.rev, 0) - coalesce(d.var, 0) - coalesce(d.ac, 0)),
        'average_fare', round(d.rev / nullif(d.pax, 0)),
        'my_share_of_market_seats', round(coalesce(mine.s, 0) / nullif(allw.s, 0), 3),
        'rivals', (select jsonb_agg(jsonb_build_object('airline', al2.code, 'computer_run', al2.is_ai, 'fare_4_weeks_out', mw.fare_e,
                                                       'round_trips_next_week', mw.trips, 'seats_next_week', mw.seats))
                     from public.market_watch mw join public.airlines al2 on al2.id = mw.airline_id
                    where mw.world_id = w.id and mw.a = m.a and mw.b = m.b and mw.airline_id <> v_a)) as x
        from public.routes rt
        join public.markets m on m.a = least(rt.origin, rt.dest) and m.b = greatest(rt.origin, rt.dest)
        left join public.route_plans pl on pl.route_id = rt.id
        left join lateral (select sum(seats_econ + seats_biz) seats, sum(pax_econ + pax_biz) pax, sum(spill) spill, sum(revenue_inr) rev,
                                  sum(var_cost_inr) var, sum(aircraft_cost_inr) ac
                             from public.route_daily where route_id = rt.id and game_day > v_d - 28) d on true
        left join lateral (select sum(seats_e + seats_b) s from public.route_weeks where route_id = rt.id and week = game.week_of(v_d + 1)) mine on true
        left join lateral (select sum(w2.seats_e + w2.seats_b) s from public.route_weeks w2 join public.routes r2 on r2.id = w2.route_id
                            where r2.world_id = w.id and r2.status = 'open' and w2.week = game.week_of(v_d + 1)
                              and least(r2.origin, r2.dest) = m.a and greatest(r2.origin, r2.dest) = m.b) allw on true
       where rt.airline_id = v_a and rt.status = 'open') y(x);

  elsif p_tool = 'route_weeks' then
    v_route := (p_args ->> 'route_id')::uuid;
    if not exists (select 1 from public.routes where id = v_route and airline_id = v_a) then
      return jsonb_build_object('error', 'Not one of this airline''s routes');
    end if;
    select jsonb_agg(jsonb_build_object('week', week, 'flown', flown_e is not null, 'round_trips', trips,
                                        'seats_economy', seats_e, 'seats_business', seats_b, 'sold_economy', bk_be + bk_l + bk_u,
                                        'sold_business', bk_b, 'economy_fare_now', price_e, 'business_fare_now', price_b,
                                        'flown_economy', flown_e, 'flown_business', flown_b, 'turned_away', spill,
                                        -- 0049: denied boarding is the overbooked travellers (compensated); travellers on flights cut are counted apart
                                        'denied_boarding', comp, 'on_cancelled_flights', round(greatest(0, coalesce(denied, 0) - coalesce(comp, 0))),
                                        'way_of_selling', strategy) order by week)
      into v_out from public.route_weeks
     where route_id = v_route and week between game.week_of(v_d + 1) - 6 and game.week_of(v_d + 1) + 8;

  elsif p_tool = 'fleet' then
    select jsonb_agg(jsonb_build_object(
      'aircraft_id', x.id, 'reg', x.reg, 'type', t.name, 'base', x.base_iata, 'status', x.status,
      'arrives_week', case when x.status = 'delivering' then game.week_of(x.available_day) end,
      'late_by_weeks', nullif(y.delay_weeks, 0), 'age_years', round((v_d - x.built_day) / 364.0, 1),
      'seats', x.seats_econ + x.seats_biz, 'business_seats', x.seats_biz, 'holding', y.holding,
      'routes', (select jsonb_agg(jsonb_build_object('route_id', ro.route_id, 'round_trips_a_week', ro.weekly_trips))
                   from public.rotations ro where ro.aircraft_id = x.id),
      'block_hours_last_7d', (select round(sum(block_h), 1) from public.aircraft_daily where aircraft_id = x.id and game_day > v_d - 7),
      'flying_day_hours', t.day_window_h,
      'result_last_7d', (select round(sum(revenue_inr - flying_cost_inr - aircraft_cost_inr)) from public.aircraft_daily
                          where aircraft_id = x.id and game_day > v_d - 7)) order by x.status, x.reg)
      into v_out
      from public.aircraft x join public.aircraft_types t on t.id = x.type_id
      left join public.aircraft_terms y on y.aircraft_id = x.id
     where x.airline_id = v_a and x.status <> 'returned';

  elsif p_tool = 'market' then
    select jsonb_build_object(
      'from', m.a, 'to', m.b, 'km', m.km, 'international', m.intl, 'reference_fare', round(m.ref_fare),
      'airlines_flying', (select jsonb_agg(jsonb_build_object('airline', al2.code, 'computer_run', al2.is_ai, 'fare_4_weeks_out', mw.fare_e,
                                                              'round_trips_next_week', mw.trips, 'seats_next_week', mw.seats))
                            from public.market_watch mw join public.airlines al2 on al2.id = mw.airline_id
                           where mw.world_id = w.id and mw.a = m.a and mw.b = m.b),
      'my_route_studies', (select jsonb_agg(jsonb_build_object('week', game.week_of(s.game_day), 'depth', s.depth,
                                                               'travellers_a_day_each_way', jsonb_build_array(s.flying_lo, s.flying_hi),
                                                               'turned_away', jsonb_build_array(s.turned_lo, s.turned_hi),
                                                               'load', jsonb_build_array(s.lf_lo, s.lf_hi)) order by s.game_day desc)
                             from public.route_studies s where s.airline_id = v_a and s.a = m.a and s.b = m.b),
      'note', 'The game never shows predicted passenger numbers; a route study gives a range.')
      into v_out
      from public.markets m where m.a = least(upper(p_args ->> 'a'), upper(p_args ->> 'b')) and m.b = greatest(upper(p_args ->> 'a'), upper(p_args ->> 'b'));
    if v_out is null then return jsonb_build_object('error', 'No market between those airports'); end if;

  elsif p_tool = 'ops_preview' then
    v_out := public.ops_preview(v_a);

  -- 0065: what the consultant may recommend, read from the register; and what else a player can do, to advise on in words
  elsif p_tool = 'actions' then
    v_out := jsonb_build_object(
      'recommend', public.action_list(true),
      'advise_in_words_only', (select coalesce(jsonb_agg(jsonb_build_object('what', x ->> 'title', 'why', x ->> 'why_not')), '[]'::jsonb)
                                 from jsonb_array_elements(public.action_list(false)) x where not (x ->> 'consultant')::boolean));

  -- 0065: how the airline sells. Its settings, the evidence for the three steps across the airline (quick_wins), and for
  -- every open route what its last four flown flight weeks earned of what the same seats could have earned with the
  -- market fully known, and where the rest went.
  elsif p_tool = 'selling' then
    v_out := jsonb_build_object(
      'autopilot_learns', game.ap_z((game.params_for(w.id) ->> 'autopilot_skill')::float8, (game.params_for(w.id) ->> 'ap_skill_top')::float8,
                                     (game.params_for(w.id) ->> 'ap_skill_ref')::float8) > 0,
      'airline', public.quick_wins(v_a),
      'routes', (select coalesce(jsonb_agg(jsonb_build_object('route_id', q.id, 'from', q.origin, 'to', q.dest,
                     'flight_weeks_flown', q.flown, 'trying_out_fares', q.trying, 'last_4_flown', q.c -> 'score', 'gap_by_cause', q.c -> 'why',
                     'more_seats_would_have_brought', q.c #> '{capacity,more_seats}', 'turned_away', q.c #> '{capacity,turned_away}',
                     'own_forecast_weeks', q.hand,
                     -- 0068: forecasts set by hand that have flown, and how many were nearer to what came than autopilot's
                     'own_forecasts_flown', (select jsonb_build_object('n', count(*), 'closer_than_autopilot', count(*) filter (where fc.closer))
                                               from public.forecast_calls fc where fc.route_id = q.id),
                     -- 0066: autopilot's health on the route (public.autopilot)
                     'not_knowing_the_market', (select jsonb_build_object('rupees_lost_in_100', x -> 'lost', 'a_week', x -> 'lost_week', 'band', x -> 'band',
                                                                          'forecast_started_from', x -> 'started')
                                                  from jsonb_array_elements(public.autopilot(v_a) -> 'routes') x where (x ->> 'route_id')::uuid = q.id)
                     ) order by q.origin, q.dest), '[]'::jsonb)
                   from (select ro.id, ro.origin, ro.dest, public.chair(v_a, ro.id) as c,
                                (select count(*) from public.route_week_scores s where s.route_id = ro.id) as flown,
                                (select case when t.end_week > game.week_of(v_d) + 1 then 'running' else 'done' end from public.price_tests t
                                  where t.airline_id = v_a and t.a = least(ro.origin, ro.dest) and t.b = greatest(ro.origin, ro.dest)) as trying,
                                (select coalesce(jsonb_agg(jsonb_build_object('week', p.week, 'pct', p.demand_pct) order by p.week), '[]'::jsonb)
                                   from public.route_week_plans p where p.route_id = ro.id and coalesce(p.demand_pct, 0) <> 0 and p.week > game.week_of(v_d)) as hand
                           from public.routes ro where ro.airline_id = v_a and ro.status = 'open') q));

  -- 0065: one route's CEO's chair (0060): seats, score and the gap by cause over its last four flown flight weeks
  elsif p_tool = 'chair' then
    v_route := (p_args ->> 'route_id')::uuid;
    if not exists (select 1 from public.routes where id = v_route and airline_id = v_a) then
      return jsonb_build_object('error', 'Not one of this airline''s routes');
    end if;
    v_out := public.chair(v_a, v_route);
    -- rivals by their seats only: an airline's name is a player's own words, and those never reach Claude
    v_out := jsonb_set(v_out #- '{capacity,rivals}', '{capacity,rival_seats_a_week}',
               coalesce((select jsonb_agg(x -> 'seats') from jsonb_array_elements(v_out #> '{capacity,rivals}') x), '[]'::jsonb));

  -- 0078: the brief, the airline on one page with the sums done by the database
  elsif p_tool = 'brief' then
    v_out := game.consultant_brief(v_a);

  -- 0081: the firm's casebook, for a report under a hire
  elsif p_tool = 'casebook' then
    if r.firm is null or r.firm = 'independent' then return jsonb_build_object('none', 'This report has no firm, so no casebook'); end if;
    v_out := game.firm_casebook(r.firm, v_a, (select h.area from public.consultant_hires h where h.id = r.hire_id));

  else
    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);
  end if;
  return coalesce(v_out, '[]'::jsonb);
end $function$;

-- public.consultant_finish
CREATE OR REPLACE FUNCTION public.consultant_finish(p_report uuid, p_ok boolean, p_report_json jsonb, p_tokens_in integer, p_tokens_cached integer, p_tokens_out integer, p_cost_usd numeric, p_error text, p_model text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.consultant_reports%rowtype;
begin
  select * into r from public.consultant_reports where id = p_report for update;
  if not found or r.status <> 'working' then raise exception 'No report is being written with that id'; end if;
  update public.consultant_reports
     set status = case when p_ok then 'done' else 'failed' end, report = p_report_json,
         tokens_in = coalesce(p_tokens_in, 0), tokens_cached = coalesce(p_tokens_cached, 0), tokens_out = coalesce(p_tokens_out, 0),
         cost_usd = coalesce(p_cost_usd, 0), error = left(p_error, 500),
         model = coalesce(p_model, model)   -- 0079: the model that answered last
   where id = p_report;
  if p_ok and r.firm is not null and r.firm <> 'independent' then   -- 0081: what the report teaches its firm
    perform game.firm_learn(p_report);
    perform game.firm_review(r.firm);
  end if;
  if not p_ok and r.hire_id is not null then   -- 0080: a report under a hire that could not be written goes back to it
    update public.consultant_hires set used = greatest(0, used - 1) where id = r.hire_id;
  end if;
  if not p_ok and r.fee_inr > 0 then   -- the fee comes back when no report could be written (a free world pays none)
    perform game.book(r.airline_id, (select game_day + 1 from public.worlds where id = r.world_id), r.fee_inr,
                      'consultant', 'Claude consultant fee refunded', r.fee_inr, true);
  end if;
end $function$;

-- public.consultant_start
CREATE OR REPLACE FUNCTION public.consultant_start(p_airline uuid, p_band text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype; s jsonb; v_fee numeric; v_id uuid; pb public.consultant_playbook%rowtype;
        bd public.ai_bands%rowtype; v_models jsonb; v_band text;
        h public.consultant_hires%rowtype; ar public.consultant_areas%rowtype; v_firm text;   -- 0080
        v_book boolean := false;   -- 0081: the firm has a casebook to show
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
  -- 0079: the band that writes it: a game admin may pick one to compare them; everyone else gets the default
  if p_band is not null and not exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin) then
    raise exception 'Only game admins may pick which models write the report';
  end if;
  -- 0080: under a hire the firm's own band writes it (an admin may still pick one to compare)
  h := game.hire_now(p_airline);
  if h.id is not null then
    select f.key, f.band into v_firm, v_band from public.consultant_firms f where f.key = h.firm;
    select * into ar from public.consultant_areas where key = h.area;
  end if;
  v_band := coalesce(p_band, v_band, (select value from game.settings where key = 'consultant_band'), 'mid');
  select * into bd from public.ai_bands where key = v_band;
  if not found then raise exception 'No such band of models: %', v_band; end if;
  select jsonb_agg(jsonb_build_object('id', m.id, 'provider', m.provider, 'model', m.model, 'name', m.name, 'free', m.free,
           'usd_mtok', jsonb_build_object('in', m.usd_mtok_in, 'out', m.usd_mtok_out,
                                          'cache_read', coalesce(m.usd_mtok_cache_read, m.usd_mtok_in),
                                          'cache_write', coalesce(m.usd_mtok_cache_write, m.usd_mtok_in))) order by m.rank)
    into v_models from public.ai_models m where m.band = v_band and m.active;
  if v_models is null then raise exception 'The % band has no models yet', v_band; end if;
  v_fee := (s ->> 'fee_inr')::numeric;
  if v_fee > 0 then perform game.book(p_airline, rw.game_day + 1, -v_fee, 'consultant', 'Claude consultant report', -v_fee); end if;
  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook, band, hire_id, firm)
  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, v_models -> 0 ->> 'id', pb.version, v_band, h.id, v_firm) returning id into v_id;
  if h.id is not null then update public.consultant_hires set used = used + 1 where id = h.id; end if;
  -- 0081: the firm reviews its open cases, and its casebook is offered (and read first) only when it has something
  if v_firm is not null and v_firm <> 'independent' then
    perform game.firm_review(v_firm);
    v_book := (select jsonb_array_length(b -> 'cases') + jsonb_array_length(b -> 'market_notes') > 0
                 from game.firm_casebook(v_firm, p_airline, h.area) b);
  end if;
  return jsonb_build_object('report_id', v_id, 'fee_inr', v_fee, 'model', v_models -> 0 ->> 'model',
                            -- 0080: the area a firm was hired for, added to the playbook
                            'playbook', pb.body || case when ar.key is not null then E'\n\n## The area you were hired for\n\n' || ar.brief
                                                      when h.id is not null then E'\n\n## The area you were hired for\n\nYou were hired for the whole airline. Look at every department and lead with what costs the most.'
                                                      else '' end,
                            'firm', v_firm, 'area', h.area,
                            'band', v_band, 'models', v_models, 'wait_seconds', bd.wait_seconds,   -- 0079
                            'actions', case when ar.key is null then public.action_list(true)   -- 0065: what the consultant may recommend (the register)
                                            else (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(public.action_list(true)) x
                                                   where x ->> 'fn' = any (ar.fns)) end,   -- 0080: only the area's
                            -- 0074: what it may ask (the list), how its report opens and how many quotes may sell forward
                            'lookups', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(public.lookup_list(false)) x
                                         where x ->> 'name' <> 'casebook' or v_book),   -- 0081
                            'opening', (select jsonb_build_object('ask', q.ask || coalesce(' This report covers ' || ar.name || ' only: ' || lower(ar.line) || '.', ''),
                                                                  'read_first', to_jsonb(coalesce(ar.read_first, q.reads)
                                                                                         || case when v_book then array['casebook'] else array[]::text[] end))
                                          from public.consultant_prompts q where q.key = 'review' and q.active),
                            'max_quotes', bd.max_quotes,   -- 0079: the band's own depth
                            'max_turns', bd.max_turns,
                            'usd_mtok', v_models -> 0 -> 'usd_mtok');
end $function$;

-- public.firm_offer
CREATE OR REPLACE FUNCTION public.firm_offer(p_airline uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare ra public.airlines%rowtype; rw public.worlds%rowtype; v_admin boolean; v_rev numeric; v_min numeric; v_full boolean;
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then raise exception 'This is not your airline'; end if;
  select * into rw from public.worlds where id = ra.world_id;
  v_admin := coalesce((select is_admin from public.profiles where user_id = auth.uid()), false);
  v_rev := game.revenue_28d(p_airline);
  v_min := game.param('firm_min_revenue_28d');
  v_full := game.ai_month_share() >= game.param('firm_book_at_budget');
  return jsonb_build_object(
    'on', game.wparam(rw.id, 'consultant_on') >= 1, 'admin', v_admin,
    'revenue_28d', round(v_rev), 'min_revenue_28d', v_min, 'big_enough', v_rev >= v_min or v_admin,
    'price_mult_world', game.wparam(rw.id, 'firm_price_mult'), 'whole_mult', game.param('firm_whole_mult'),
    'hire', game.hire_json(game.hire_now(p_airline)), 'independent', game.hire_json(game.hire_now(p_airline, true)),
    'months', '[1, 3, 6]'::jsonb,
    'areas', (select coalesce(jsonb_agg(jsonb_build_object('key', a.key, 'name', a.name, 'line', a.line) order by a.sort), '[]'::jsonb)
                from public.consultant_areas a where a.active),
    'firms', (select coalesce(jsonb_agg(jsonb_build_object(
        'key', f.key, 'name', f.name, 'line', f.line, 'strong_in', to_jsonb(f.strong_in), 'reports_month', f.reports_month,
        'band', f.band, 'models', (select jsonb_agg(m.name order by m.rank) from public.ai_models m where m.band = f.band and m.active),
        'seats', game.firm_seats(rw.id, f.key), 'taken', game.firm_taken(rw.id, f.key, rw.game_day),
        'mult', game.firm_mult(rw.id, f.key),
        'score', case when f.band is not null then game.firm_score(f.key) end,   -- 0081: its record, every world
        'month_area_inr', game.firm_price(p_airline, f.key, 'commercial', 1),
        'month_whole_inr', game.firm_price(p_airline, f.key, null, 1),
        'why_not', case
          when f.band is not null and not exists (select 1 from public.ai_models m where m.band = f.band and m.active) then 'Not taking clients yet'
          when game.firm_seats(rw.id, f.key) is not null and game.firm_taken(rw.id, f.key, rw.game_day) >= game.firm_seats(rw.id, f.key) then 'Full: every seat is taken'
          when f.band is not null and v_full and not v_admin then 'Fully booked this month'
        end) order by f.sort), '[]'::jsonb)
                from public.consultant_firms f where f.active));
end $function$;

-- public.admin_firms
CREATE OR REPLACE FUNCTION public.admin_firms(p_world uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype;
begin
  perform game.require_admin();
  select * into rw from public.worlds where id = p_world;
  if not found then raise exception 'No such world'; end if;
  return jsonb_build_object('world', rw.name, 'week', game.week_of(rw.game_day), 'ai_month_share', round(game.ai_month_share(), 3),
    'firms', (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'name', f.name, 'band', f.band, 'active', f.active,
        'price_pct', f.price_pct, 'reports_month', f.reports_month, 'seats_per_10', f.seats_per_10,
        'seats', game.firm_seats(rw.id, f.key), 'taken', game.firm_taken(rw.id, f.key, rw.game_day), 'mult', game.firm_mult(rw.id, f.key),
        'hires', (select count(*) from public.consultant_hires h where h.world_id = rw.id and h.firm = f.key),
        'fees_inr', (select coalesce(sum(h.price_inr), 0) from public.consultant_hires h where h.world_id = rw.id and h.firm = f.key),
        'reports', (select count(*) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key and r.status = 'done'),
        'ai_usd', (select round(coalesce(sum(r.cost_usd), 0), 4) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key),
        'score', game.firm_score(f.key),   -- 0081: every world
        'notes', (select count(*) from public.firm_notes n where n.firm = f.key))
        order by f.sort), '[]'::jsonb) from public.consultant_firms f),
    'hires', (select coalesce(jsonb_agg(game.hire_json(h) || jsonb_build_object('airline', a.code) order by h.made_at desc), '[]'::jsonb)
                from public.consultant_hires h join public.airlines a on a.id = h.airline_id where h.world_id = rw.id));
end $function$;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
