-- Migration 0075 (spec 14.63; stage 2 of spec section 25; the owner, 14 Dec 2026, 12:20 IST: "I'll let you take call as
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

  else
    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);
  end if;
  return coalesce(v_out, '[]'::jsonb);
end $function$;

-- game.prune_logs
CREATE OR REPLACE FUNCTION game.prune_logs()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_keep interval := make_interval(days => game.param('log_keep_days')::int);
begin
  delete from public.activity_log where at < now() - v_keep;
  delete from public.app_events where at < now() - v_keep;
  delete from public.engine_runs where at < now() - v_keep;
  delete from public.door_log where at < now() - v_keep;   -- 0075
  begin   -- the scheduler's own record of every minute (pg_cron), where there is one; never stop the scheduler over it
    if to_regclass('cron.job_run_details') is not null then
      execute 'delete from cron.job_run_details where end_time < now() - $1'
        using make_interval(days => game.param('log_cron_keep_days')::int);
    end if;
  exception when others then null;
  end;
end $function$;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
