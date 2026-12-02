-- Migration 0049: ASK and RPK in the quarterly reports, and the consultant reads the airline measures (spec 15, 2 Dec 2026).
--
-- No rule changes. quarterly_reports gains ask and rpk (public, as airlines publish capacity and traffic), written by
-- game.day_quarter and filled in for every quarter already reported from airline_daily. The consultant's look-up adds
-- RPK, RASK, CASK, CASK ex-fuel and yield for the last 28 days and ASK and RPK by quarter; playbook version 3 names the
-- measures and explains 0047's delay costs, missed connections and brand speeds. Fixed: the routes look-up gave every route
-- a load factor of 0 (whole numbers divided; the consultant's report of 30 Nov 2026 noticed and worked around it). Also fixed:
-- the cost per seat-km against the industry gave only the industry's figure (the airline's own is now beside it); the route's
-- weeks called every traveller who did not fly 'denied boarding' (now the overbooked only, with those on cut flights apart);
-- a lasting change (new duty rules, an airport opening) showed until week 1.

alter table public.quarterly_reports add column if not exists ask numeric,   -- seats x km flown in the quarter
  add column if not exists rpk numeric;                                       -- passengers x km flown in the quarter

-- quarter q covers days 91(q-1)+1 to 91q (game.day_quarter runs on day 91q)
update public.quarterly_reports q set ask = s.ask, rpk = s.rpk
  from (select airline_id, ((game_day + 90) / 91) as quarter, sum(ask) as ask, sum(rpk) as rpk
          from public.airline_daily group by airline_id, (game_day + 90) / 91) s
 where s.airline_id = q.airline_id and s.quarter = q.quarter and q.ask is null;

-- playbook version 3: the measures by name, and what 0047 changed
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 8. The airline measures\n'
  || E'Use the industry''s names, as annual reports do, and say each once in plain words.\n'
  || E'- ASK (available seat-km): seats flown times km; the measure of an airline''s size. RPK (revenue passenger-km): passengers times km.\n'
  || E'- Load factor: RPK over ASK. RASK and CASK: revenue and operating cost per ASK; money is made when RASK is above CASK.\n'
  || E'- CASK ex-fuel: costs the airline controls, without fuel; compare it across quarters to see whether the airline is getting leaner.\n'
  || E'- Yield: ticket revenue per RPK. A higher yield with a falling load factor often means fares are too high.\n'
  || E'- Quarters carry ask and rpk: growth in ASK is growth in size; a share of the world''s ASK is a share of its capacity.\n'
  || E'\n## 9. Delays and brand\n'
  || E'- Late flights come from how much of their flying day each aircraft uses, and from the operating style and maintenance plan. '
  || E'Each region''s passenger rules price a delay: meals, a night, refunds, cash compensation (India pays none for a delay, '
  || E'but Rs 10,000 for a missed connection 3 hours late). Crews are paid overtime. The cost is delays_and_missed_connections.\n'
  || E'- Connecting travellers on a late first flight miss their onward flight and wait for the next one; more flights on the onward route shorten the wait.\n'
  || E'- Brand falls fast (half the gap in about 2.5 weeks) and rebuilds slowly (about 6.5 weeks), toward brand_heading_to. '
  || E'Long delays, missed connections and cancellations lower it. Recommend the operating style or fewer hours an aircraft '
  || E'when delays cost more than the style''s extra fuel.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;

-- game.day_quarter
CREATE OR REPLACE FUNCTION game.day_quarter(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  rec record;
  v_q int := p_day / 91;
  v_n int;
begin
  select * into rw from public.worlds where id = p_world;

  insert into public.quarterly_reports (airline_id, quarter, revenue, op_profit, net_profit, pax, load_factor, rask, cask,
                                        otp, brand, net_worth, ask, rpk)
  select al.id, v_q, s.rev, s.rev - s.cost, s.rev - s.cost - s.interest + s.earned, s.pax,
         round(s.rpk / nullif(s.ask, 0), 4), round(s.rev / nullif(s.ask, 0), 3), round(s.cost / nullif(s.ask, 0), 3),
         al.otp, al.brand, round(fin.cash_inr - fin.debt_inr + coalesce(ast.v, 0) - coalesce(adv.v, 0)),
         s.ask, s.rpk   -- 0049
    from public.airlines al
    join public.airline_finance fin on fin.airline_id = al.id
    join (select airline_id, sum(rev_ticket + rev_anc) as rev, sum(c_interest) as interest, sum(pax) as pax,
                 sum(ask) as ask, sum(rpk) as rpk,
                 sum(c_fuel + c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead
                     + c_other + c_depr + c_insurance) as cost, sum(i_cash) as earned
            from public.airline_daily where game_day > p_day - 91 and game_day <= p_day group by airline_id) s
      on s.airline_id = al.id
    left join (select airline_id,
                      sum(deposit_inr + case when holding = 'owned' and ordered_day is null
                            then game.book_value_usd(price_usd, start_day, p_day) * rw.fx_inr_usd else 0 end
                          - coalesce(loan_usd, 0) * rw.fx_inr_usd - loan_inr) as v
                 from public.aircraft_terms group by airline_id) ast on ast.airline_id = al.id
    left join (select airline_id, 2 * sum(rev_e + rev_b) as v from public.route_weeks   -- 0019: tickets sold, not yet flown
                where world_id = p_world and week > game.week_of(p_day) group by airline_id) adv on adv.airline_id = al.id
   where al.world_id = p_world and al.status = 'active';

  -- 0033: tax on the quarter's profit after losses carried forward (the world's region rate), paid today
  with t as (
    select q.airline_id, q.net_profit as pre, fin.tax_loss_inr as cf, game.wparam(p_world, 'tax_rate') as rate
      from public.quarterly_reports q
      join public.airline_finance fin on fin.airline_id = q.airline_id
      join public.airlines al on al.id = q.airline_id
     where al.world_id = p_world and q.quarter = v_q),
  x as (select airline_id, pre, round(rate * greatest(0, pre - cf)) as tax,
               case when pre < 0 then cf - pre else greatest(0, cf - pre) end as cf_new from t),
  f as (update public.airline_finance fin set cash_inr = fin.cash_inr - x.tax, tax_loss_inr = x.cf_new
          from x where fin.airline_id = x.airline_id returning fin.airline_id),
  d as (update public.airline_daily d set c_tax = x.tax from x where d.airline_id = x.airline_id and d.game_day = p_day and x.tax > 0
        returning d.airline_id),
  tr as (insert into public.transactions (airline_id, game_day, kind, amount_inr, note, pnl_inr)
         select x.airline_id, p_day, 'tax', -x.tax, 'Tax on quarter ' || v_q || '''s profit', 0 from x where x.tax > 0 returning 1)
  update public.quarterly_reports q set tax_inr = x.tax, net_profit = q.net_profit - x.tax, net_worth = q.net_worth - x.tax
    from x where q.airline_id = x.airline_id and q.quarter = v_q;

  -- season score: net worth + 5 x profit after interest and tax of the last four quarters, less one starting stake for
  -- each administration (0033). Computer-run airlines are not ranked.
  update public.quarterly_reports q
     set score = round(q.net_worth + game.param('score_profit_mult')
                 * (select sum(h.net_profit) from public.quarterly_reports h
                     where h.airline_id = q.airline_id and h.quarter > v_q - 4 and h.quarter <= v_q)
                 - al.administrations * game.param('restart_score_mult') * game.wparam(p_world, 'start_cash_inr'))
    from public.airlines al
   where al.id = q.airline_id and al.world_id = p_world and q.quarter = v_q;
  update public.quarterly_reports q set rank = s.rk
    from (select h.airline_id, rank() over (order by h.score desc) as rk
            from public.quarterly_reports h join public.airlines al on al.id = h.airline_id
           where al.world_id = p_world and h.quarter = v_q and not al.is_ai) s
   where q.airline_id = s.airline_id and q.quarter = v_q;

  insert into public.news (world_id, game_day, kind, body)
  select p_world, p_day, 'results', 'Quarter ' || v_q || ' results are out. Leaders: ' || string_agg(s.name, ', ' order by s.rank) || '.'
    from (select al.name, q.rank from public.quarterly_reports q join public.airlines al on al.id = q.airline_id
           where al.world_id = p_world and q.quarter = v_q and q.rank <= 3) s
  having count(*) > 0;

  -- lessors add aircraft, up to the target
  for rec in select type_id, target from public.pool_targets where world_id = p_world loop
    select count(*) into v_n from public.aircraft where world_id = p_world and type_id = rec.type_id and status = 'pool';
    perform game.fill_pool(p_world, rec.type_id,
                           least(ceil(rec.target * game.param('pool_refill_share'))::int, rec.target - v_n), p_day);
  end loop;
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
  if not found then raise exception 'No such report'; end if;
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

  elsif p_tool = 'what_works_where' then
    select jsonb_agg(jsonb_build_object('sector', band, 'airlines_on_market', shape, 'way_of_selling', strategy, 'routes', routes,
                                        'load', round(load, 3), 'fare_vs_reference', round(fare_index, 3), 'revenue_per_seat_vs_reference', round(rev_index, 3)))
      into v_out from public.sector_insights
     where world_id = w.id and week = (select max(week) from public.sector_insights where world_id = w.id);

  elsif p_tool = 'ops_preview' then
    v_out := public.ops_preview(v_a);

  else
    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);
  end if;
  return coalesce(v_out, '[]'::jsonb);
end $function$;
