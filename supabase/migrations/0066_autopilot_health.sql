-- 0066: autopilot on a route, with its health (spec 14.54; the closing list of section 23, third merge).
-- The owner's asks of 9 Dec in place of the price test's button: tell the player what autopilot is doing and learning on
-- a route, and show its health there in red, orange and green. The rule he agreed on 11 Dec:
--   health = the money a route lost through not knowing the market (the forecast gone wrong, the price read wrong,
--   rivals' fares seen late: the score's causes c_fc, c_ps, c_rv) out of what its flight weeks could have earned with the
--   market fully known (could), over the airline's last four flown flight weeks. Rupees lost in every 100.
--   Green under health_green (3), orange up to health_red (10), red above: "yes okay", 11 Dec.
-- Read only: public.autopilot(airline, route) gives it for one route or for every open route, least known first, with
-- what autopilot is doing there (flight weeks flown and what its forecast started from; trying out fares: not yet,
-- from next week, week n of 4, done) and the last 26 flown weeks of the same figure. Nothing in the engine changes.
-- No button comes with it (principle 11: nothing to press). The paid way to know a market sooner is the route study
-- that already sits on the route page: what a study changes now shows here.
-- The consultant (principle 14): the selling look-up carries each route's health, and the playbook says what it means.

insert into public.game_params (key, num, note) values
('health_green', 3, 'autopilot''s health on a route: green while it loses less than this many rupees in 100 through not knowing the market (0066)'),
('health_red', 10, 'and red above this many; orange between (0066)');

create or replace function public.autopilot(p_airline uuid, p_route uuid default null) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; j jsonb; v_learns boolean; v_list boolean; v_nxt int; v_g numeric; v_r numeric; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  if p_route is not null and not exists (select 1 from public.routes x where x.id = p_route and x.airline_id = p_airline) then
    raise exception 'Not your route'; end if;
  j := game.params_for(a.world_id);
  v_learns := game.ap_z(case when a.is_ai then coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8) else (j ->> 'autopilot_skill')::float8 end,
                        (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8) > 0;
  v_list := not a.is_ai and coalesce((select n.pricing = 'list' from public.airline_rm n where n.airline_id = p_airline), false);
  v_g := game.param('health_green'); v_r := game.param('health_red');
  select (w.game_day + 6) / 7 + 1 into v_nxt from public.worlds w where w.id = a.world_id;

  with
  -- every flown flight week of the airline with a score; k counts its weeks back from the latest (as the chair, 0060)
  sc as (
    select s.route_id, s.week, s.could::float8 as could,
           (coalesce(s.c_fc, 0) + coalesce(s.c_ps, 0) + coalesce(s.c_rv, 0))::float8 as lost,
           coalesce(s.c_fc, 0)::float8 as fc, coalesce(s.c_ps, 0)::float8 as ps, coalesce(s.c_rv, 0)::float8 as rv,
           dense_rank() over (order by s.week desc) as k
      from public.route_week_scores s join public.routes x on x.id = s.route_id
     where x.airline_id = p_airline),
  h as (
    select route_id, count(*)::int as weeks, sum(could) as could, sum(lost) as lost, sum(fc) as fc, sum(ps) as ps, sum(rv) as rv
      from sc where k <= 4 group by route_id),
  -- the same figure week by week: each flown week with the three before it on that route, the last 26
  tr as (
    select route_id, week, k,
           sum(lost) over w4 / nullif(sum(could) over w4, 0) as share
      from sc window w4 as (partition by route_id order by week rows between 3 preceding and current row)),
  rt as (
    select x.id, x.origin, x.dest from public.routes x
     where x.airline_id = p_airline and x.status = 'open' and (p_route is null or x.id = p_route)),
  o as (
    select rt.id, rt.origin, rt.dest, coalesce(kn.flown, 0) as flown, coalesce(kn.prior_src, 'none') as started,
           coalesce(h.weeks, 0) as weeks,
           case when h.could > 0 then round((100 * h.lost / h.could)::numeric, 1) end as per100,
           case when h.weeks > 0 then round((h.lost / h.weeks)::numeric) end as lost_week,
           case when h.weeks > 0 then jsonb_build_object('forecast', round((h.fc / h.weeks)::numeric), 'price', round((h.ps / h.weeks)::numeric),
                                                         'rivals', round((h.rv / h.weeks)::numeric)) end as by_cause,
           case pt.state when 'early' then 'early' when 'open' then 'soon' when 'running' then 'running' when 'known' then 'done' end as fares,
           case when pt.state = 'running' then greatest(0, v_nxt - pt.start_week) end as fares_done,
           case when pt.state = 'running' then pt.end_week - pt.start_week end as fares_weeks,
           case when pt.state = 'early' then greatest(1, game.param('ptest_min_flown')::int - coalesce(pt.weeks, 0)) end as fares_in,
           (select coalesce(jsonb_agg(jsonb_build_array(t.week, round((100 * t.share)::numeric, 1)) order by t.week), '[]'::jsonb)
              from tr t where t.route_id = rt.id and t.k <= 26 and t.share is not null) as trend
      from rt
      left join h on h.route_id = rt.id
      left join game.route_knowledge kn on kn.route_id = rt.id
      left join game.ptest_routes(p_airline) pt on pt.route_id = rt.id)
  select coalesce(jsonb_agg(jsonb_build_object(
           'route_id', o.id, 'origin', o.origin, 'dest', o.dest, 'flown', o.flown, 'started', o.started, 'weeks', o.weeks,
           'lost', o.per100, 'lost_week', o.lost_week, 'by', o.by_cause,
           'band', case when o.per100 is null then null when o.per100 < v_g then 'green' when o.per100 <= v_r then 'orange' else 'red' end,
           'fares', o.fares, 'fares_done', o.fares_done, 'fares_weeks', o.fares_weeks, 'fares_in', o.fares_in, 'trend', o.trend)
           order by o.lost_week desc nulls last, o.origin, o.dest), '[]'::jsonb)
    into v_out from o;
  return jsonb_build_object('learns', v_learns, 'pricing', case when v_list then 'list' else 'autopilot' end,
                            'green', v_g, 'red', v_r, 'routes', case when v_learns and not v_list then v_out else '[]'::jsonb end);
end $$;
revoke all on function public.autopilot(uuid, uuid) from public, anon;
grant execute on function public.autopilot(uuid, uuid) to authenticated, service_role;

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 12. How well autopilot knows a route\n'
  || E'The look-up selling gives every route not_knowing_the_market: the rupees in every 100 its last four flown flight weeks lost through the forecast, the price estimate and rivals'' fares seen late, taken together; what that is in money a week; a band (green under 3, orange 3 to 10, red over 10); the flight weeks flown; and what the forecast started from (none: a rough guess; quick or full: a route study).\n'
  || E'- Red or orange on a route in its first two months is the price of learning it; say so, and do not call it a fault. It falls as the route flies.\n'
  || E'- Red on a route flown for three months or more is a problem worth naming: look at its gap by cause. If the forecast leads, something changed that autopilot has not caught up with, or a festival is ahead: a forecast for those flight weeks (set_forecast) is the lever, and only with a reason from the data.\n'
  || E'- A route that started from none and is red: a route study would have cut its first weeks'' loss. Recommend a study (route_study) before the next route opens, not for a route already flown for months.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;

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
