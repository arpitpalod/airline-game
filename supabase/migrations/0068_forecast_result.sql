-- 0068: the result of a forecast set by hand, once its flight week has flown (spec 14.56; the closing list of
-- section 23, merge 4b; section 21: "the result of each hand setting in the feed once its week has flown").
--
-- The rule. When a flight week flies with a forecast set by hand on it (set_forecast, 0061), three figures are counted
-- for that city pair and week, all as multiples of the market's expected travellers:
--   came      = the travellers who came: by type, expected x hidden demand x the week's swing (what game.rm_arrivals sells to)
--   autopilot = its own forecast as the week flew (pg_temp._r2.fcm; 1 where it knows every market)
--   yours     = autopilot's forecast x the hand setting (1 + pct/100)
-- The row keeps pct, came_pct = came against autopilot's forecast (percent), and closer = your forecast was nearer to
-- what came than autopilot's (on a ratio scale: |ln(came/yours)| < |ln(came/autopilot)|); beside them the flight
-- week's score (earned, what it could have earned, what it lost to the forecast: route_week_scores).
-- One private line goes to the airline's feed (news kind 'call'). No game rule changes: nothing here is read by the engine.

create table public.forecast_calls (
  route_id   uuid not null references public.routes(id) on delete cascade,
  week       integer not null,
  world_id   uuid not null references public.worlds(id) on delete cascade,
  airline_id uuid not null references public.airlines(id) on delete cascade,
  game_day   integer not null,
  pct        integer not null,   -- the forecast set by hand, against autopilot's (percent)
  came_pct   numeric not null,   -- the travellers who came, against autopilot's forecast (percent)
  closer     boolean not null,   -- the hand forecast was nearer to what came than autopilot's
  earned     real,               -- the flight week's score (route_week_scores): earned,
  could      real,               --   what the same seats could have earned with the market fully known,
  c_fc       real,               --   and what was lost to the forecast
  primary key (route_id, week)
);
create index forecast_calls_airline_idx on public.forecast_calls (airline_id);
create index forecast_calls_world_idx on public.forecast_calls (world_id);
alter table public.forecast_calls enable row level security;
grant select on public.forecast_calls to authenticated;
create policy read_own on public.forecast_calls for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));

create or replace function game.rm_calls(p_world uuid, p_day integer) returns void
language plpgsql set search_path to '' as $$
declare v_w int := game.week_of(p_day);
begin
  if to_regclass('pg_temp._r2') is null or to_regclass('pg_temp._m2') is null then return; end if;
  with c as (
    insert into public.forecast_calls (route_id, week, world_id, airline_id, game_day, pct, came_pct, closer, earned, could, c_fc)
    select z.route_id, z.week, p_world, z.airline_id, p_day, round((z.infl - 1) * 100)::int,
           round(((t.came / z.fcm - 1) * 100)::numeric, 1),
           abs(ln(t.came / (z.fcm * z.infl))) < abs(ln(t.came / z.fcm)),
           s.earned, s.could, s.c_fc
      from pg_temp._r2 z
      join pg_temp._m2 q on q.a = z.a and q.b = z.b and q.week = z.week
      cross join lateral (select greatest(1e-6, (q.tb * q.gb + q.tl * q.gl + q.tu * q.gu) * q.nz / nullif(q.tb + q.tl + q.tu, 0))::float8 as came) t
      left join public.route_week_scores s on s.route_id = z.route_id and s.week = z.week
     where z.week = v_w and round((z.infl - 1) * 100) <> 0 and z.infl > 0 and z.fcm > 0 and t.came is not null
    on conflict (route_id, week) do nothing
    returning route_id, week, airline_id, pct, came_pct, closer, earned, could)
  insert into public.news (world_id, game_day, airline_id, kind, body, private)
  select p_world, p_day, c.airline_id, 'call',
         ao.city || ' – ' || ad.city || ', week ' || c.week || ': you forecast ' || abs(c.pct) || '% '
           || case when c.pct > 0 then 'more' else 'fewer' end || ' travellers than autopilot; '
           || case when abs(c.came_pct) < 0.5 then 'as many came as it expected'
                   else round(abs(c.came_pct)) || '% ' || case when c.came_pct > 0 then 'more' else 'fewer' end || ' came than it expected' end
           || '. ' || case when c.closer then 'Your forecast was closer.' else 'Autopilot''s was closer.' end
           || case when c.could > 0 then ' The week earned ' || round((100 * c.earned / c.could)::numeric) || ' in every 100 it could.' else '' end,
         true
    from c
    join public.routes r on r.id = c.route_id
    join public.airports ao on ao.iata = r.origin
    join public.airports ad on ad.iata = r.dest;
end $$;
revoke all on function game.rm_calls(uuid, integer) from public, anon, authenticated;

-- game.rm_sell
CREATE OR REPLACE FUNCTION game.rm_sell(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
  v_near int := game.param('rm_near_weeks')::int;
  v_es float8 := greatest(1, game.param('rm_early_scale'))::float8;
  v_ed float8 := game.param('rm_early_dom')::float8;
  v_ei float8 := game.param('rm_early_intl')::float8;
  v_ee float8 := game.param('rm_early_event')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_region text := game.world_region(p_world);
  t int;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  perform game.ptest_week(p_world, p_day);   -- 0063: price tests that cannot finish are dropped; computer-run airlines start theirs
  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route
  perform game.rm_setup(p_world, p_day);
  perform game.rm_arrivals(true);
  perform game.rm_bands();

  -- connections (as the first engine's network selling): each a pair of the airline's routes through one airport
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;

  -- ---------- seven days of selling ----------
  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections sell the whole week's on this day, at their routes' fares and bid prices then
  update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - p_day >= saver_days;
  perform game.rm_attract();
  perform game.rm_price(0, true);
  update pg_temp._cn2 c set p1 = r1.cpct * r1.ps, p2 = r2.cpct * r2.ps,
         open_ = r1.cpct * r1.ps >= r1.bpe and r2.cpct * r2.ps >= r2.bpe
           and least(r1.cap_e - r1.s_e, r1.cshare * r1.cap_e - r1.s_cx) > 0.5
           and least(r2.cap_e - r2.s_e, r2.cshare * r2.cap_e - r2.s_cx) > 0.5
    from pg_temp._r2 r1, pg_temp._r2 r2
   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;
  update pg_temp._cn2 c set
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  perform game.rm_attract();
  perform game.rm_oracle(0);   -- 0056: what each seat worth would bring this step (reads only)
  perform game.rm_connect();
  perform game.rm_book();

  -- far flight weeks are done for the week: set them aside
  drop table if exists pg_temp._r2f;
  create temp table _r2f on commit drop as select * from pg_temp._r2 where dw > 1;
  delete from pg_temp._r2 where dw > 1;
  drop table if exists pg_temp._b2f;
  create temp table _b2f on commit drop as select b.* from pg_temp._b2 b join pg_temp._r2f f on f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._b2 b using pg_temp._r2f f where f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
  update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0;   -- connections sold on day one

  -- days two to seven: near flight weeks only, priced each morning
  for t in 1..6 loop
    update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - (p_day + t) >= saver_days;
    perform game.rm_attract();
    perform game.rm_price(t, false);
    perform game.rm_attract();
    perform game.rm_oracle(t);   -- 0056
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
end $function$;

-- public.chair_weeks
CREATE OR REPLACE FUNCTION public.chair_weeks(p_airline uuid, p_route uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.airlines%rowtype; r public.routes%rowtype; v_last int; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  select * into r from public.routes where id = p_route and airline_id = p_airline;
  if not found then raise exception 'Not your route'; end if;
  select (w.game_day + 6) / 7 into v_last from public.worlds w where w.id = a.world_id;   -- the last week of selling

  with
  -- the share of seats sold by weeks before departure, over the route's last 13 flown flight weeks
  usual as (
    select h.week - h.sell_week as n, avg((h.t_be + h.t_l + h.t_u + h.t_b) / nullif(h.seats_e + h.seats_b, 0))::float8 as share
      from public.route_week_history h
     where h.route_id = p_route and h.week - h.sell_week >= 0
       and h.week in (select x.week from public.route_weeks x where x.route_id = p_route and x.flown_e is not null order by x.week desc limit 13)
     group by 1),
  wk as (
    select x.week, x.week - v_last as n, (x.seats_e + x.seats_b)::float8 as seats,
           (x.seats_e + coalesce(x.ob_e, 0) + x.seats_b)::float8 as cap,
           (x.bk_be + x.bk_l + x.bk_u + x.bk_b)::float8 as sold, us.share,
           case when x.saver_open is false then x.price_f else x.price_e end as fare, wp.demand_pct as pct
      from public.route_weeks x
      left join usual us on us.n = x.week - v_last
      left join public.route_week_plans wp on wp.route_id = x.route_id and wp.week = x.week
     where x.route_id = p_route and x.flown_e is null and x.week > v_last and x.seats_e > 0
       and r.status = 'open')   -- a closed route has no week to decide on
  select jsonb_build_object(
      'week_now', v_last,
      'pricing', coalesce((select n.pricing from public.airline_rm n where n.airline_id = p_airline), 'autopilot'),
      -- 0068: the airline's own forecasts on this route that have flown, and how many were nearer than autopilot's
      'calls', (select jsonb_build_object('n', count(*), 'closer', count(*) filter (where fc.closer)) from public.forecast_calls fc where fc.route_id = p_route),
      'usual', coalesce((select jsonb_agg(jsonb_build_object('n', u.n, 'share', round(u.share::numeric, 4)) order by u.n) from usual u), '[]'::jsonb),
      'weeks', coalesce((select jsonb_agg(jsonb_build_object('week', wk.week, 'n', wk.n, 'seats', round(wk.seats::numeric), 'sold', round(wk.sold::numeric),
                 'fare', wk.fare, 'usual', round(wk.share::numeric, 4), 'pct', wk.pct,
                 -- worth a look: the rules of 0052's flight weeks to look at
                 'kind', case when wk.n >= 2 and wk.sold >= 0.97 * wk.cap then 'sold_out_early'
                              when wk.share is not null and wk.n <= 12 and wk.sold / wk.seats > wk.share + 0.15 then 'ahead'
                              when wk.share is not null and wk.n <= 6 and wk.sold / wk.seats < wk.share - 0.15 then 'behind' end) order by wk.week)
                 from wk), '[]'::jsonb))
    into v_out;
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

-- ---------- the consultant's playbook, version 7 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 13. The player''s own forecasts\n\n'
  || 'A player may move autopilot''s forecast for chosen flight weeks of a route (set_forecast). When such a week flies, the game counts the travellers who came against autopilot''s forecast and against the player''s. The look-up selling gives, per route, own_forecast_weeks (set and not yet flown) and own_forecasts_flown: how many have flown and how many were closer than autopilot''s. '
  || 'Where most of a route''s flown forecasts were not closer, say so with the two numbers and recommend handing the weeks still ahead back to autopilot (set_forecast with pct 0). Where most were closer, the player reads that market better than autopilot does: say that too. Fewer than three flown forecasts prove nothing either way: tag it Guessing.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
