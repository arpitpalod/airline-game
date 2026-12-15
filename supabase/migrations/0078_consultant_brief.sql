-- Migration 0078 (spec 25.6; the consultant firms, step 1 of 5, the owner's "Start coding" of 15 Dec 2026, 01:16 IST;
-- the design is the Project doc airline-game/CONSULTANT-FIRMS.md): THE BRIEF AND THE AI BILL. No game rule changes:
-- nothing here is read by the engine.
--   * Look-up `brief` (game.consultant_brief, answered by public.consultant_data, so the in-game consultant and the
--     door both get it): one short answer with the sums already done by the database. Money with the ticket money for
--     flights not yet flown taken out; the last 28 days; each cost line against the industry in rupees; every
--     aircraft's cost a week, result, how long it is held and what giving it back costs (all over the same 28 days);
--     every route's result, load, fare against its reference, what its last four flown weeks earned of what they could
--     and where the rest went, autopilot's health, the market hints with the routes whose area they name; each maintenance
--     plan and operating style as a change in cost a week; and a few flags worked out in rupees. The owner's test of
--     14 Dec found the consultant doing these sums by hand from six long look-ups (airline-game/CONSULTANT-DOOR-TEST.md).
--   * public.admin_ai_bill(days): THE AI BILL, game admins only, read only. Each report's tokens and cost, split into
--     the playbook and tools, each look-up (the API counts tokens per turn; a turn's new tokens are shared among its
--     look-ups by characters) and the consultant's writing; the door's look-ups (tokens estimated from characters,
--     at the ratio the reports measure); each look-up on average; the month against the budget. App: Admin's card
--     "The AI bill".
--   * Game values ai_inr_per_usd (90) and ai_chars_per_token (3, until the reports measure it), brief_aircraft_dear (1.5).
--   * Playbook version 13 (section 18: start from the brief), the ready questions read the brief first, and so does
--     the door's brief. The edge functions are unchanged.

insert into public.game_params (key, num, note) values
  ('ai_inr_per_usd', 90, 'The AI bill: real rupees to a US dollar, to show the bill in rupees (0078)'),
  ('ai_chars_per_token', 3, 'The AI bill: characters in a token, for look-ups whose tokens the API does not count (the door) until the in-game reports have measured it (0078)'),
  ('brief_aircraft_dear', 1.5, 'The consultant''s brief: an aircraft is flagged when it costs this many times the fleet''s middle aircraft for each seat (0078)');

-- does a market hint (game.gem_hints' "where") name an area this route touches?
create function game.hint_touches(p_where text, p_a text, p_b text) returns boolean
language sql stable set search_path to '' as $$
  select exists (
    select 1 from (values (p_a, p_b), (p_b, p_a)) e(x, y)
      join public.airports ax on ax.iata = e.x join public.airports ay on ay.iata = e.y
     where p_where = game.gem_area(e.x)
        or p_where = game.gem_area(e.x) || ' and ' || ay.city
        or (p_where like '% and its country'
            and ax.country = (select c.country from public.airports c where c.city = left(p_where, length(p_where) - 16)
                               order by c.pax_m desc nulls last limit 1)))
$$;

-- the brief: everything a consultant needs first, with the sums done here
create function game.consultant_brief(p_airline uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare
  al public.airlines%rowtype; f public.airline_finance%rowtype; w public.worlds%rowtype;
  v_d int; v_wk int; v_adv numeric; v_free numeric; s record; v_op numeric; v_mid numeric;
  v_hints jsonb; v_ap jsonb; v_full text; v_lines jsonb; v_air jsonb; v_routes jsonb; v_ops jsonb; v_flags jsonb := '[]'::jsonb;
  o jsonb; x record; g record;
begin
  select * into al from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  select * into w from public.worlds where id = al.world_id;
  select * into f from public.airline_finance where airline_id = p_airline;
  v_d := w.game_day; v_wk := game.week_of(v_d + 1);
  v_adv := coalesce((select aw.advance_inr from public.airline_weeks aw where aw.airline_id = p_airline order by aw.week desc limit 1), 0);
  v_free := f.cash_inr - v_adv;
  v_hints := coalesce(game.gem_hints(w.id, p_airline, v_wk), '[]'::jsonb);

  -- the last 28 days, as overview counts them
  select sum(d.rev_ticket + d.rev_anc) as rev,
         sum(d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent + d.c_slots + d.c_dist + d.c_marketing + d.c_overhead
             + d.c_other + d.c_depr + d.c_insurance) as cost,
         sum(d.c_delay + d.c_comp) as late, sum(d.i_cash) as interest, sum(d.ask) as ask, sum(d.rpk) as rpk,
         sum(d.flights) as flights, sum(d.late_flights) as late_n, sum(d.cancelled) as cancelled
    into s from public.airline_daily d where d.airline_id = p_airline and d.game_day > v_d - 28;
  v_op := coalesce(s.rev, 0) - coalesce(s.cost, 0);

  -- each cost line against the industry's middle airline, per seat-km (as overview), and what the difference came to
  -- in rupees over the last 28 days' seat-km
  select coalesce(jsonb_agg(jsonb_build_object('line', b.line, 'vs_industry_pct', round(100 * (y.v / nullif(b.median_inr_ask, 0) - 1)),
                                               'extra_28d', round((y.v - b.median_inr_ask) * s.ask))
                            order by (y.v - b.median_inr_ask) desc), '[]'::jsonb)
    into v_lines
    from public.cost_benchmarks b
    join (select z.line, z.v / nullif(p.ask, 0) as v
            from (select sum(ask) as ask, sum(c_fuel) as fuel, sum(c_rent + c_depr + c_insurance) as aircraft, sum(c_maint) as maint,
                         sum(c_crew) as crew, sum(c_airport + c_slots) as airports, sum(c_dist + c_marketing) as sales, sum(c_overhead) as office
                    from public.airline_daily where airline_id = p_airline and game_day > v_d - game.param('benchmark_days')) p
           cross join lateral (values ('fuel', p.fuel), ('aircraft', p.aircraft), ('maintenance', p.maint), ('crew', p.crew),
                                      ('airports', p.airports), ('sales', p.sales), ('office', p.office)) z(line, v)) y on y.line = b.line
   where b.world_id = w.id and b.week = (select max(week) from public.cost_benchmarks where world_id = w.id) and y.v is not null;

  -- every aircraft over the same 28 days: what it costs a week, what it made, how long it is held, what giving it back
  -- costs. per_seat (cost a week for each seat) is only for the flags and is taken out below.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'aircraft_id', a.id, 'reg', a.reg, 'type', t.name, 'seats', a.seats_econ + a.seats_biz, 'holding', y.holding,
           'status', nullif(a.status, 'active'), 'cost_week', round(d.cost / nullif(d.days, 0) * 7), 'result_28d', round(d.result),
           'held_until_week', case y.holding when 'lease' then game.week_of(y.lease_end_day) when 'wet' then game.week_of(y.wet_min_until) end,
           'return_fee', case when y.holding in ('lease', 'wet') and a.status <> 'delivering'
                              then (public.price_quote(p_airline, 'return', a.id, null) ->> 'fee_inr')::numeric end,
           'flies', (select jsonb_agg(ro2.origin || '-' || ro2.dest || ' ' || ro.weekly_trips order by ro2.origin, ro2.dest)
                       from public.rotations ro join public.routes ro2 on ro2.id = ro.route_id where ro.aircraft_id = a.id),
           'per_seat', d.cost / nullif(d.days, 0) * 7 / nullif(a.seats_econ + a.seats_biz, 0)))
           order by d.result nulls first), '[]'::jsonb)
    into v_air
    from public.aircraft a join public.aircraft_types t on t.id = a.type_id
    left join public.aircraft_terms y on y.aircraft_id = a.id
    left join lateral (select sum(ad.aircraft_cost_inr) as cost, sum(ad.revenue_inr - ad.flying_cost_inr - ad.aircraft_cost_inr) as result,
                              count(distinct ad.game_day) as days
                         from public.aircraft_daily ad where ad.aircraft_id = a.id and ad.game_day > v_d - 28) d on true
   where a.airline_id = p_airline and a.status <> 'returned';
  select percentile_cont(0.5) within group (order by (z ->> 'per_seat')::numeric) into v_mid
    from jsonb_array_elements(v_air) z where z ? 'per_seat';

  -- every open route, worst first
  v_ap := coalesce(public.autopilot(p_airline) -> 'routes', '[]'::jsonb);
  select coalesce(jsonb_agg(jsonb_strip_nulls(q.j) order by q.res nulls first), '[]'::jsonb) into v_routes from (
    select coalesce(d.rev, 0) - coalesce(d.var, 0) - coalesce(d.ac, 0) as res, jsonb_build_object(
      'route_id', rt.id, 'route', rt.origin || '-' || rt.dest,
      'result_28d', round(coalesce(d.rev, 0) - coalesce(d.var, 0) - coalesce(d.ac, 0)),
      'load_pct', round(100.0 * d.pax / nullif(d.seats, 0)),
      'fare_vs_reference_pct', round(100 * ((d.rev / nullif(d.pax, 0)) / nullif(m.ref_fare * coalesce(w.fare_index, 1), 0) - 1)),
      'turned_away_28d', nullif(d.spill, 0),
      'rivals', (select count(*) from public.market_watch mw where mw.world_id = w.id and mw.a = m.a and mw.b = m.b and mw.airline_id <> p_airline),
      'seat_share_pct', round(100 * coalesce(mine.s, 0) / nullif(allw.s, 0)),
      'earned_of_could_pct', round(100 * (c #>> '{score,earned}')::numeric / nullif((c #>> '{score,could}')::numeric, 0)),
      'lost_last_4_flown_weeks', case when (c #>> '{score,could}')::numeric > 0 then
          jsonb_build_object('forecast', round((c #>> '{why,forecast}')::numeric), 'price', round((c #>> '{why,price}')::numeric),
                             'rivals', round((c #>> '{why,rivals}')::numeric), 'way_of_selling', round((c #>> '{why,ways}')::numeric)) end,
      'autopilot', (select jsonb_build_object('band', z -> 'band', 'lost_a_week', z -> 'lost_week')
                      from jsonb_array_elements(v_ap) z where (z ->> 'route_id')::uuid = rt.id),
      '_e', c #> '{score,earned}', '_c', c #> '{score,could}') as j
      from public.routes rt
      join public.markets m on m.a = least(rt.origin, rt.dest) and m.b = greatest(rt.origin, rt.dest)
      cross join lateral (select public.chair(p_airline, rt.id) as c) ch
      left join lateral (select sum(seats_econ + seats_biz) seats, sum(pax_econ + pax_biz) pax, sum(spill) spill, sum(revenue_inr) rev,
                                sum(var_cost_inr) var, sum(aircraft_cost_inr) ac
                           from public.route_daily where route_id = rt.id and game_day > v_d - 28) d on true
      left join lateral (select sum(seats_e + seats_b) s from public.route_weeks where route_id = rt.id and week = v_wk) mine on true
      left join lateral (select sum(w2.seats_e + w2.seats_b) s from public.route_weeks w2 join public.routes r2 on r2.id = w2.route_id
                          where r2.world_id = w.id and r2.status = 'open' and w2.week = v_wk
                            and least(r2.origin, r2.dest) = m.a and greatest(r2.origin, r2.dest) = m.b) allw on true
     where rt.airline_id = p_airline and rt.status = 'open') q;

  -- each market hint once, with the routes it names an area of ("every route" where it touches them all, as a hint about
  -- the hub's own area does)
  select coalesce(jsonb_agg(z.h || jsonb_strip_nulls(jsonb_build_object('routes',
           case when n.touch = 0 then null when n.touch = n.total then to_jsonb('every route'::text) else n.list end)) order by z.i), '[]'::jsonb)
    into v_hints
    from jsonb_array_elements(v_hints) with ordinality z(h, i)
    cross join lateral (select count(*) filter (where game.hint_touches(z.h ->> 'where', rt.origin, rt.dest)) as touch, count(*) as total,
                               jsonb_agg(rt.origin || '-' || rt.dest order by rt.origin, rt.dest)
                                 filter (where game.hint_touches(z.h ->> 'where', rt.origin, rt.dest)) as list
                          from public.routes rt where rt.airline_id = p_airline and rt.status = 'open') n;

  -- each maintenance plan and operating style as a change in cost a week against the airline's own (ops_preview)
  o := public.ops_preview(p_airline);
  select coalesce(jsonb_agg(z.j), '[]'::jsonb) into v_ops from (
    select jsonb_strip_nulls(jsonb_build_object('choice', 'maintenance ' || (p ->> 'key'),
             'change_in_cost_a_week', round((p ->> 'cost_week')::numeric - (c ->> 'cost_week')::numeric),
             'one_off', nullif((p ->> 'setup_inr')::numeric, 0),
             'groundings_a_quarter', p -> 'groundings_qtr', 'days_grounded_a_quarter', p -> 'days_qtr',
             'on_time_change_pct', nullif(round(100 * ((p ->> 'otp_delta')::numeric - (c ->> 'otp_delta')::numeric)), 0),
             'locked_weeks', nullif((p ->> 'lock_weeks')::numeric, 0))) as j
      from jsonb_array_elements(o -> 'plans') p,
           lateral (select c from jsonb_array_elements(o -> 'plans') c where c ->> 'key' = o ->> 'plan') cc
     where p ->> 'key' <> o ->> 'plan'
    union all
    select jsonb_strip_nulls(jsonb_build_object('choice', 'operating style ' || (p ->> 'key'),
             'change_in_cost_a_week', round((p ->> 'fuel_week')::numeric + (p ->> 'delay_week')::numeric + (p ->> 'other_week')::numeric
                                            - (c ->> 'fuel_week')::numeric - (c ->> 'delay_week')::numeric - (c ->> 'other_week')::numeric),
             'on_time_pct', round(100 * (p ->> 'otp')::numeric), 'brand_change', nullif((p ->> 'brand_delta')::numeric, 0),
             'round_trips_that_no_longer_fit', nullif(greatest(0, (p ->> 'trips_week')::int - (p ->> 'trips_fit')::int), 0))) as j
      from jsonb_array_elements(o -> 'styles') p,
           lateral (select c from jsonb_array_elements(o -> 'styles') c where c ->> 'key' = o ->> 'style') cc
     where p ->> 'key' <> o ->> 'style') z;

  -- ---------- flags, in rupees ----------
  if v_op < 0 then
    v_flags := v_flags || to_jsonb(format('The last 28 days lost %s from flying (%s%% of revenue). Free cash (cash less %s of ticket money for flights not yet flown) lasts about %s weeks at that pace; interest on cash brought %s.',
      game.money_text(w.id, -v_op), round(100 * -v_op / nullif(s.rev, 0), 1), game.money_text(w.id, v_adv),
      round(greatest(v_free, 0) / (-v_op / 4)), game.money_text(w.id, s.interest)));
  elsif s.rev is not null then
    v_flags := v_flags || to_jsonb(format('The last 28 days made %s from flying (%s%% of revenue).', game.money_text(w.id, v_op), round(100 * v_op / nullif(s.rev, 0), 1)));
  end if;
  for x in select z ->> 'reg' as reg, z ->> 'holding' as holding, (z ->> 'cost_week')::numeric as cost_week,
                  (z ->> 'result_28d')::numeric as result, (z ->> 'per_seat')::numeric as per_seat
             from jsonb_array_elements(v_air) z
            where (z ->> 'per_seat')::numeric > game.param('brief_aircraft_dear') * v_mid order by (z ->> 'per_seat')::numeric desc loop
    v_flags := v_flags || to_jsonb(format('%s (%s) costs %s a week, %s times the fleet''s middle aircraft for each seat; it made %s in 28 days.',
      x.reg, x.holding, game.money_text(w.id, x.cost_week), round(x.per_seat / v_mid, 1), game.money_text(w.id, x.result)));
  end loop;
  if coalesce(s.late, 0) > 0 then
    v_flags := v_flags || to_jsonb(format('Delays and cancellations cost %s in 28 days (%s%% of revenue): %s of %s flights late, %s cancelled.',
      game.money_text(w.id, s.late), round(100 * s.late / nullif(s.rev, 0), 1), round(s.late_n), round(s.flights), round(s.cancelled)));
  end if;
  select sum((z ->> '_e')::numeric) as e, sum((z ->> '_c')::numeric) as c,
         sum((z #>> '{lost_last_4_flown_weeks,forecast}')::numeric) as fc, sum((z #>> '{lost_last_4_flown_weeks,price}')::numeric) as pr,
         sum((z #>> '{lost_last_4_flown_weeks,rivals}')::numeric) as rv, sum((z #>> '{lost_last_4_flown_weeks,way_of_selling}')::numeric) as wy
    into g from jsonb_array_elements(v_routes) z where (z ->> '_c')::numeric > 0;
  if g.c > 0 then
    v_flags := v_flags || to_jsonb(format('In their last four flown weeks the routes earned %s of the %s the same seats could have with the market fully known (%s%%). The rest: forecasting %s, price %s, rivals %s, way of selling %s.',
      game.money_text(w.id, g.e), game.money_text(w.id, g.c), round(100 * g.e / g.c), game.money_text(w.id, g.fc),
      game.money_text(w.id, g.pr), game.money_text(w.id, g.rv), game.money_text(w.id, g.wy)));
  end if;
  select string_agg(z ->> 'route', ', ') into v_full from jsonb_array_elements(v_routes) z
   where (z ->> 'load_pct')::numeric >= 95 and (z ->> 'turned_away_28d')::numeric > 0;
  if v_full is not null then
    v_flags := v_flags || to_jsonb(format('Full and turning travellers away (95%% of seats or more): %s.', v_full));
  end if;
  -- the working figures leave the answer
  select coalesce(jsonb_agg(z.v - 'per_seat' order by z.i), '[]'::jsonb) into v_air from jsonb_array_elements(v_air) with ordinality z(v, i);
  select coalesce(jsonb_agg(z.v - '_e' - '_c' order by z.i), '[]'::jsonb) into v_routes from jsonb_array_elements(v_routes) with ordinality z(v, i);

  return jsonb_build_object(
    'week', v_wk, 'flying_since_week', game.week_of(al.first_flight_day),
    'money', jsonb_build_object('cash', round(f.cash_inr), 'ticket_money_for_flights_not_yet_flown', round(v_adv),
                                'free_cash', round(v_free), 'debt', round(f.debt_inr), 'credit_unused', round(greatest(0, f.credit_limit_inr - f.debt_inr))),
    'last_28_days', jsonb_build_object('revenue', round(s.rev), 'costs', round(s.cost), 'result', round(v_op),
                                       'margin_pct', round(100 * v_op / nullif(s.rev, 0), 1), 'load_pct', round(100 * s.rpk / nullif(s.ask, 0), 1),
                                       'rask', round(s.rev / nullif(s.ask, 0), 3), 'cask', round(s.cost / nullif(s.ask, 0), 3),
                                       'on_time_pct', round(100 * al.otp, 1), 'brand', round(al.brand, 1),
                                       'brand_heading_to', round(least(100, greatest(0, al.brand_target)), 1),
                                       'delays_and_cancellations', round(s.late), 'interest_on_cash', round(s.interest)),
    'costs_vs_industry', v_lines,
    'aircraft', v_air,
    'routes', v_routes,
    'ops_choices', v_ops,
    'fuel_in_13_weeks_expected_pct', round(100 * ((o ->> 'fuel_expected')::numeric / nullif((o ->> 'fuel_price')::numeric, 0) - 1)),
    'market_hints', v_hints,
    'flags', v_flags);
end $$;
revoke all on function game.consultant_brief(uuid) from public, anon, authenticated;

insert into public.consultant_lookups (name, kind, does, fields, sort) values
('brief', 'data', 'Start here: the airline on one page, with the sums done. Money (with the ticket money for flights not yet flown taken out), the last 28 days, each cost line against the industry in rupees, every aircraft''s cost a week, result, how long it is held and what giving it back costs, every route''s result, load, fare against its reference, what its last four flown weeks earned of what they could and where the rest went, autopilot''s health, the market hints with the routes whose area they name, each maintenance plan and operating style as a change in cost a week, and flags. Every figure is the airline''s own, over the last 28 days unless it says otherwise; rupees unless it says per cent.', '[]', 0);

-- the ready questions read the brief first; the door's brief says so
update public.consultant_prompts set reads = array['brief', 'actions'] where key = 'review';
update public.consultant_prompts set reads = array['brief', 'actions', 'chair', 'route_weeks', 'connection_quote'] where key = 'route';
update public.consultant_prompts set reads = array['brief', 'actions', 'fleet', 'market'] where key = 'aircraft';
update public.consultant_prompts set reads = array['brief', 'actions', 'ops_preview'] where key = 'cash';
update public.consultant_prompts set reads = array['brief', 'actions', 'selling', 'chair', 'connection_quote'] where key = 'hub';
update game.settings set value = replace(value, 'Start with the look-ups actions, overview, selling and routes.',
                                         'Start with the look-ups brief and actions; the others go deeper.')
 where key = 'door_brief';

-- ---------- the playbook: start from the brief ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body
  || E'\n\n## 18. The brief: start here\n\n'
  || 'The look-up brief is the airline on one page with the sums already done by the game: money with the ticket money for flights not yet flown taken out, the last 28 days, each cost line against the industry in rupees, every aircraft and route over the same 28 days, what each route''s last four flown weeks earned of what they could and why, each maintenance plan and operating style as a change in cost a week, and flags. Read it first, with actions. Take its figures as they are (Certain) instead of working them out again from the longer look-ups; open overview, routes, fleet, selling or ops_preview only for a detail the brief does not carry. A market hint names an area, and the brief lists the routes that touch that area (every route, where it is the hub''s own): it may not move those routes at all, so tag what follows from it Likely at most.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;

-- ---------- the AI bill (game admins, read only) ----------
-- Each report's tokens and cost, split into the playbook and tools, each look-up and the consultant's writing; the
-- door's look-ups; each look-up on average (a report's read at its measured tokens, a door's at the measured ratio);
-- the month against the budget.
-- The rule for a report's look-up: the API counts tokens per turn. The tokens new in the turn after the look-ups ran
-- (input written to the cache, plus input not cached) are the look-ups' answers and the consultant's own writing of the
-- turn before, sent back; less that writing, they are shared among the turn's look-ups by characters. A look-up is paid
-- at the cache-writing price once and at the cache-reading price in every later turn. Where no turn followed, and at
-- the door (whose consultant is not the game's), tokens are characters over the ratio the reports measured
-- (ai_chars_per_token until there is one); the door's cost is what reading it once would cost at the game's prices.
create function public.admin_ai_bill(p_days int default 7) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare
  v_in numeric := game.param('consultant_usd_mtok_in'); v_cw numeric := game.param('consultant_usd_mtok_cache_write');
  v_cr numeric := game.param('consultant_usd_mtok_cache_read'); v_out numeric := game.param('consultant_usd_mtok_out');
  v_fx numeric := game.param('ai_inr_per_usd'); v_ratio numeric; v_measured boolean; v_bill jsonb; v_reports jsonb; v_door jsonb; v_avg jsonb; v_month jsonb;
begin
  perform game.require_admin();
  -- every look-up answer the reports sent, with its share of the next turn's new tokens (null where no turn followed)
  with t as (select r.id, tr.trace from public.consultant_reports r join public.consultant_traces tr on tr.report_id = r.id
              where r.created_at > now() - make_interval(days => greatest(1, p_days))),
  turns as (select t.id, (tt ->> 'turn')::int as n,
                   coalesce((tt #>> '{usage,input_tokens}')::numeric, 0) + coalesce((tt #>> '{usage,cache_creation_input_tokens}')::numeric, 0) as fresh,
                   coalesce((tt #>> '{usage,output_tokens}')::numeric, 0) as wrote, tt -> 'results' as results,
                   max((tt ->> 'turn')::int) over (partition by t.id) as last_turn
              from t, jsonb_array_elements(t.trace -> 'turns') tt),
  res as (select tu.id, tu.n, tu.last_turn, x ->> 'name' as name, length(coalesce(x ->> 'content', '')) as chars, tu.wrote
            from turns tu, jsonb_array_elements(coalesce(tu.results, '[]'::jsonb)) x)
  select coalesce(jsonb_agg(jsonb_build_object('report', q.id, 'turn', q.n, 'last_turn', q.last_turn, 'name', q.name, 'chars', q.chars,
           'tokens', q.tokens)), '[]'::jsonb)
    into v_bill
    from (select res.id, res.n, res.last_turn, res.name, res.chars,
                 greatest(0, nx.fresh - res.wrote) * res.chars / nullif(sum(res.chars) over (partition by res.id, res.n), 0) as tokens
            from res left join turns nx on nx.id = res.id and nx.n = res.n + 1) q;
  select sum((b ->> 'tokens')::numeric) / nullif(sum((b ->> 'chars')::numeric), 0) into v_ratio
    from jsonb_array_elements(v_bill) b where (b ->> 'tokens')::numeric > 0;
  v_measured := v_ratio is not null;
  v_ratio := coalesce(v_ratio, 1 / game.param('ai_chars_per_token'));
  select coalesce(jsonb_agg(case when (b ->> 'tokens') is null then jsonb_set(b, '{tokens}', to_jsonb((b ->> 'chars')::numeric * v_ratio)) else b end), '[]'::jsonb)
    into v_bill from jsonb_array_elements(v_bill) b;

  select coalesce(jsonb_agg(z.j order by z.at desc), '[]'::jsonb) into v_reports from (
    select r.created_at as at, jsonb_build_object(
      'at', r.created_at, 'airline', al.code, 'model', r.model, 'status', r.status, 'turns', jsonb_array_length(coalesce(tr.trace -> 'turns', '[]'::jsonb)),
      'tokens', jsonb_build_object('fresh', r.tokens_in, 'cached', r.tokens_cached, 'written', r.tokens_out),
      'usd', r.cost_usd, 'inr', round(r.cost_usd * v_fx, 2),
      'lines', coalesce((
        select jsonb_agg(l.j order by l.k, l.turn)
          from (select 0 as k, 1 as turn, jsonb_build_object('what', 'playbook and tools', 'turn', 1,
                         'tokens', round((tr.trace #>> '{turns,0,usage,cache_creation_input_tokens}')::numeric),
                         'usd', round(((tr.trace #>> '{turns,0,usage,cache_creation_input_tokens}')::numeric * v_cw
                                       + (tr.trace #>> '{turns,0,usage,cache_read_input_tokens}')::numeric * v_cr) / 1e6, 4)) as j
                 union all
                select 1, (b ->> 'turn')::int, jsonb_build_object('what', b ->> 'name', 'turn', (b ->> 'turn')::int, 'chars', (b ->> 'chars')::int,
                         'tokens', round((b ->> 'tokens')::numeric),
                         'usd', round((b ->> 'tokens')::numeric * (v_cw + v_cr * greatest(0, (b ->> 'last_turn')::int - (b ->> 'turn')::int - 1)) / 1e6, 4))
                  from jsonb_array_elements(v_bill) b where (b ->> 'report')::uuid = r.id
                 union all
                select 2, (tt ->> 'turn')::int, jsonb_build_object('what', 'the consultant''s writing', 'turn', (tt ->> 'turn')::int,
                         'tokens', (tt #>> '{usage,output_tokens}')::numeric,
                         'usd', round((tt #>> '{usage,output_tokens}')::numeric * v_out / 1e6, 4))
                  from jsonb_array_elements(coalesce(tr.trace -> 'turns', '[]'::jsonb)) tt where tt -> 'usage' is not null) l), '[]'::jsonb)) as j
      from public.consultant_reports r join public.airlines al on al.id = r.airline_id
      left join public.consultant_traces tr on tr.report_id = r.id
     where r.created_at > now() - make_interval(days => greatest(1, p_days))) z;

  select coalesce(jsonb_agg(z.j order by z.day desc, z.code), '[]'::jsonb) into v_door from (
    select (dl.at at time zone 'utc')::date as day, al.code, jsonb_build_object('day', (dl.at at time zone 'utc')::date, 'airline', al.code,
             'calls', count(*), 'refused', count(*) filter (where dl.refused is not null), 'chars', sum(dl.chars),
             'tokens_about', round(sum(dl.chars) * v_ratio),
             'usd_if_read_once', round(sum(dl.chars) * v_ratio * v_in / 1e6, 4), 'inr_if_read_once', round(sum(dl.chars) * v_ratio * v_in / 1e6 * v_fx, 2)) as j
      from public.door_log dl join public.airlines al on al.id = dl.airline_id
     where dl.at > now() - make_interval(days => greatest(1, p_days))
     group by 1, 2) z;

  -- each look-up on average, the reports and the door together: what one read of it costs
  -- (a report's read counts its measured tokens; a door's read, its characters at the measured ratio)
  select coalesce(jsonb_agg(jsonb_build_object('name', z.name, 'reads', z.n, 'chars', round(z.c), 'tokens', round(z.t),
                                               'usd_a_read', round(z.t * v_in / 1e6, 4), 'inr_a_read', round(z.t * v_in / 1e6 * v_fx, 2))
                            order by z.t desc), '[]'::jsonb)
    into v_avg
    from (select u.name, count(*) as n, avg(u.chars) as c, avg(u.tokens) as t from (
            select b ->> 'name', (b ->> 'chars')::int, (b ->> 'tokens')::numeric from jsonb_array_elements(v_bill) b
            union all
            select dl.name, dl.chars, dl.chars * v_ratio from public.door_log dl where dl.refused is null and dl.chars is not null
                                                                and dl.at > now() - make_interval(days => greatest(1, p_days))) u(name, chars, tokens)
          group by u.name) z;

  select jsonb_build_object('spent_usd', coalesce(sum(r.cost_usd), 0), 'spent_inr', round(coalesce(sum(r.cost_usd), 0) * v_fx, 2),
                            'budget_usd', game.param('consultant_budget_usd_month'),
                            'spent_pct', round(100 * coalesce(sum(r.cost_usd), 0) / nullif(game.param('consultant_budget_usd_month'), 0), 1),
                            'reports', count(*))
    into v_month
    from public.consultant_reports r where r.created_at >= date_trunc('month', now());

  return jsonb_build_object('days', greatest(1, p_days), 'month', v_month, 'tokens_a_char', round(v_ratio, 4),
                            'ratio_measured', v_measured,
                            'by_lookup', v_avg, 'reports', v_reports, 'door', v_door);
end $$;
revoke all on function public.admin_ai_bill(int) from public, anon;
grant execute on function public.admin_ai_bill(int) to authenticated;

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

  else
    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);
  end if;
  return coalesce(v_out, '[]'::jsonb);
end $function$;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
