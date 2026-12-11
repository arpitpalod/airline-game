-- 0067: the old selling screens go, and their functions with them (spec 14.55; the closing list of section 23,
-- merge 4, first half). The list is section 21's (agreed 3 Dec 2026): the week sheet and its levers, Compare the ways,
-- a route's own overbooking, Saver closing and way of selling, the Seats on sale graph, What works where, the practice
-- flight, How it compares. What a player chooses about selling is now: fares on the price list or autopilot's, the way of
-- selling, overbooking and Saver closing for the whole airline (set_pricing, set_rm_network), where an international
-- route sells (set_sell_where), connections over a route (set_network) and a forecast for chosen flight weeks
-- (set_forecast). One rule changes with it, the third point below; nothing else in any result does (the 200-day
-- season with that point put back prints the fingerprint from before).
--
--  * Gone: public.set_strategy (a way of selling for one route), public.set_rm_route (overbooking and Saver closing for
--    one route), public.set_rm_weeks (the week sheet's levers: a way of selling, overbooking, Saver closing, a fare floor
--    and ceiling for chosen flight weeks), public.rm_week (the week sheet) and public.rm_alerts (flight weeks to look at).
--  * public.set_forecast stands by itself (it used set_rm_weeks for its checks and its write): the same checks, the same
--    row. A week out of range now says "The forecast can be set for flight weeks a to b".
--  * THE ONE RULE THAT CHANGES: a player's new route sells the airline's way from its first day (game.route_plan_new
--    took Balanced whatever the airline had chosen, and the app then set the way picked when opening it; with no
--    setting on a route any more, nothing could have put a new route right but saving the airline's way again).
--  * Players' routes in worlds still open: any overbooking or Saver closing of the route's own is cleared, and where an
--    airline's routes sold in different ways they all take the way most of them had, which becomes the airline's.
--    Flight weeks keep only a forecast set by hand. (Live, 11 Dec: no player has a route in an open world.)
--  * route_plans.strategy, overbook and saver_days and route_week_plans' older columns stay, because the engine reads
--    them: the computer-run airlines still choose a way of selling route by route and answer a new rival there
--    (game.bot_selling, unchanged). Nothing a player can call writes them any more.
--  * What works where (public.sector_insights) is for admins only: the computer-run airlines still read it; no player
--    screen does, so the consultant no longer does either (look-up what_works_where gone; playbook version 6).
--  * The register (0065): the rows of the three dropped actions go; game.register_gaps() stays empty.

drop function public.set_strategy(uuid, uuid, text);
drop function public.set_rm_route(uuid, uuid, text, integer);
drop function public.rm_week(uuid, uuid, integer);
drop function public.rm_alerts(uuid, uuid);

-- ---------- the forecast for chosen flight weeks, by itself ----------
create or replace function public.set_forecast(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer) returns integer
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype; v_first int; v_last int; v_n int;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  if p_pct is null or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;
  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then
    raise exception 'Fares are on the price list: let autopilot move them first'; end if;
  if not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_first := (rw.game_day + 6) / 7 + 1;   -- the next week of selling: a forecast counts from there
  v_last := v_first + game.param('sale_weeks')::int - 1;
  if exists (select 1 from unnest(p_weeks) x where x is null or x < v_first or x > v_last) then
    raise exception 'The forecast can be set for flight weeks % to %', v_first, v_last; end if;
  insert into public.route_week_plans (route_id, week, demand_pct, set_day)
  select p_route, q.w, nullif(p_pct, 0), rw.game_day from (select distinct x as w from unnest(p_weeks) x) q
  on conflict (route_id, week) do update set demand_pct = excluded.demand_pct, set_day = excluded.set_day;
  get diagnostics v_n = row_count;
  -- 0 hands the weeks back to autopilot: a week with nothing set has no row
  delete from public.route_week_plans wp
   where wp.route_id = p_route and wp.week = any (p_weeks)
     and wp.policy is null and wp.overbook is null and wp.saver_days is null and wp.fare_min is null and wp.fare_max is null and wp.demand_pct is null;
  return v_n;
end $$;
revoke all on function public.set_forecast(uuid, uuid, integer[], integer) from public, anon;
grant execute on function public.set_forecast(uuid, uuid, integer[], integer) to authenticated, service_role;

drop function public.set_rm_weeks(uuid, uuid, integer, integer, jsonb);

-- ---------- players' routes in worlds still open: one way for the airline, nothing of the route's or the week's own ----------
-- an airline from before 0058 has no row of airline-wide choices: it gets one holding what the engine used for it
insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
select al.id, 'balanced', 'standard', 7, 'autopilot'
  from public.airlines al join public.worlds w on w.id = al.world_id and w.status <> 'ended'
 where not al.is_ai and not exists (select 1 from public.airline_rm n where n.airline_id = al.id);
-- the airline's way: the way most of its open routes sell today
with way as (
  select al.id as airline_id, mode() within group (order by pl.strategy) as policy
    from public.airlines al
    join public.worlds w on w.id = al.world_id and w.status <> 'ended'
    join public.routes r on r.airline_id = al.id and r.status = 'open'
    join public.route_plans pl on pl.route_id = r.id
   where not al.is_ai
   group by al.id)
update public.airline_rm n set policy = way.policy from way where way.airline_id = n.airline_id and n.policy is distinct from way.policy;

update public.route_plans pl
   set strategy = n.policy, overbook = null, saver_days = null
  from public.routes r
  join public.airlines al on al.id = r.airline_id and not al.is_ai
  join public.worlds w on w.id = al.world_id and w.status <> 'ended'
  join public.airline_rm n on n.airline_id = al.id
 where r.id = pl.route_id and r.status = 'open'
   and (pl.overbook is not null or pl.saver_days is not null or pl.strategy is distinct from n.policy);

update public.route_week_plans wp
   set policy = null, overbook = null, saver_days = null, fare_min = null, fare_max = null
  from public.routes r
  join public.airlines al on al.id = r.airline_id
  join public.worlds w on w.id = al.world_id and w.status <> 'ended'
 where r.id = wp.route_id
   and (wp.policy is not null or wp.overbook is not null or wp.saver_days is not null or wp.fare_min is not null or wp.fare_max is not null);
delete from public.route_week_plans wp using public.routes r, public.airlines al, public.worlds w
 where r.id = wp.route_id and al.id = r.airline_id and w.id = al.world_id and w.status <> 'ended' and wp.demand_pct is null;

-- ---------- What works where: the computer-run airlines' own; no player reads it ----------
drop policy if exists read_all on public.sector_insights;
create policy read_admin on public.sector_insights for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- the register ----------
delete from public.player_actions where fn in ('set_strategy', 'set_rm_route', 'set_rm_weeks');
update public.player_actions
   set does = replace(does, 'policy is the way of selling for every route at once (it replaces each route''s own): Balanced is autopilot''s own way.',
                      'policy is the way of selling for every route of the airline (a route has none of its own): Balanced is autopilot''s own way; the look-up chair shows under ways what another way has cost a route on its last four flown weeks.')
 where fn = 'set_rm_network';
update public.player_actions set does = 'Sells the coming flight weeks forward under another way of selling, overbooking or Saver closing for the whole airline. Changes nothing.'
 where fn = 'rm_preview';
do $$ begin
  if not exists (select 1 from public.player_actions where fn = 'set_rm_network' and does like '%a route has none of its own%') then
    raise exception 'the register row of set_rm_network was not rewritten'; end if;
  if exists (select 1 from game.register_gaps()) then
    raise exception 'the register is missing: %', (select string_agg(g::text, ', ') from game.register_gaps() g); end if;
end $$;

-- ---------- the consultant's playbook, version 6 ----------
do $$ begin
  if (select position('A way of selling that costs money: back to Balanced (set_strategy).' in p.body)
        from public.consultant_playbook p where p.active order by p.version desc limit 1) = 0 then
    raise exception 'the playbook no longer holds the sentence to rewrite'; end if;
end $$;
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model,
       replace(p.body, 'A way of selling that costs money: back to Balanced (set_strategy).',
               'A way of selling that costs money: back to Balanced, for the whole airline (set_rm_network); a route has no way of selling, overbooking or Saver closing of its own.')
  from public.consultant_playbook p where p.active order by p.version desc limit 1;

-- game.route_plan_new
CREATE OR REPLACE FUNCTION game.route_plan_new()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  insert into public.route_plans (route_id, airline_id, strategy)
  select new.id, new.airline_id, coalesce((select game.bot_pick(al.code) from public.airlines al where al.id = new.airline_id and al.is_ai),
                                          -- 0067: a player's route sells the airline's way (it has none of its own)
                                          (select n.policy from public.airline_rm n where n.airline_id = new.airline_id), 'balanced')
  on conflict do nothing;
  return null;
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
