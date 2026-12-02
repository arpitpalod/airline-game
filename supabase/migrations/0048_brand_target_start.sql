-- Migration 0048: the smoothed brand target starts at the airline's brand, not at one day's target (spec 14.38).
--
-- 0047 started an airline's smoothed target (airlines.brand_target) at its first day's target. On a day with a grounding a
-- small airline's day target can be far below zero (300 points per unit share of flights cancelled), and brand then fell
-- at 4% a day for about two weeks for no lasting reason (seen in a rolled-back live day in Test World, 2 Dec 2026). Now the
-- target starts at the brand and moves a tenth of the way to each day's target, from the first day. Every airline's
-- target is set back to its brand once, so the first days under 0047 leave nothing behind.
update public.airlines set brand_target = brand;

-- game.day_results
CREATE OR REPLACE FUNCTION game.day_results(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
-- The day, stage 4 of 4: results (0043: moved here unchanged; called in order by its parent)
declare
  rw public.worlds%rowtype;
  g record;
  v_sb numeric; v_sl numeric; v_su numeric; v_grow numeric;
  v_pbh numeric; v_res numeric := game.param('pilot_reserve'); v_aug_bh numeric := game.param('pilot_aug_bh'); v_aug numeric := game.param('pilot_aug_mult');
  -- 0047: delays and missed connections (game values; the region's rules are read below)
  v_delays boolean := game.param('delays_on') >= 1;
  v_tail numeric := game.param('delay_tail_h'); v_tail_k numeric := game.param('delay_tail_k');
  v_night numeric := game.param('delay_night_share'); v_take numeric := game.param('delay_refund_take');
  v_crew_mult numeric := game.param('delay_crew_mult'); v_buf numeric := game.param('conn_buffer_h');
  v_up numeric := game.param('brand_drift_up'); v_down numeric := game.param('brand_drift_down');
  v_long_k numeric := game.param('brand_long_k'); v_miss_k numeric := game.param('brand_miss_k');
  v_tsm numeric := game.param('brand_target_smooth');
  v_mh1 numeric; v_mh2 numeric; v_mh3 numeric; v_meal numeric; v_hh numeric; v_hotel numeric; v_rh numeric; v_rhi numeric;
  v_h1 numeric; v_h2 numeric; v_h3 numeric; v_ci1 numeric; v_ci2 numeric; v_ci3 numeric; v_cb1 numeric; v_cb2 numeric; v_cb3 numeric;
  v_cf1 numeric; v_cf2 numeric; v_cf3 numeric; v_km1 numeric; v_km2 numeric; v_cc1 numeric; v_cc2 numeric; v_cc3 numeric;
  v_mis_den numeric; v_mis_h numeric; v_den numeric; v_den_fm numeric;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._gd;
  -- Step 6: results
  -- What holding each aircraft costs a day (migration 0017): rent, wet-lease hours, or depreciation and loan interest for
  -- an owned one, plus its cabin crew's base pay (and the flat pilot cost in a world without pilots). Pilot salaries, head
  -- office and marketing are not split by aircraft.
  insert into pg_temp._acx (aircraft_id, airline_id, fixed, bh)
  select ac.id, tm.airline_id,
         case tm.holding
           when 'lease' then tm.lease_usd_month * coalesce(ox.fx, rw.fx_inr_usd) / 30.33
           when 'wet' then tm.wet_usd_bh * coalesce(ox.fx, rw.fx_inr_usd) * greatest(g.wet_min_hours_day, coalesce(u.bh, 0))
           else tm.price_usd * rw.fx_inr_usd * g.depreciation_year / 364
                + case when tm.loan_usd > 0 then tm.loan_usd * g.loan_rate_year / 364 * coalesce(ox.fx, rw.fx_inr_usd) else 0 end
                + tm.loan_inr * game.wparam(p_world, 'loan_rate_inr_year') / 364 end
         + case when tm.holding = 'wet' then 0 else
             case when rw.pilots then 0 else t.pilot_fixed_inr_day * g.pay_mult end
             + game.cabin_crew(rw.crew_rule, ac.seats_econ + ac.seats_biz) * g.cabin_fixed_inr_day
             -- 0033: hull insurance on the aircraft's value (new price less depreciation, at least 40%)
             + t.price_usd_m * 1e6 * rw.fx_inr_usd * greatest(0.4, 1 - g.depreciation_year * greatest(0, p_day - ac.built_day) / 364.0)
               * g.insurance_year / 364 end,
         coalesce(u.bh, 0)
    from public.aircraft ac
    join public.aircraft_terms tm on tm.aircraft_id = ac.id
    join public.aircraft_types t on t.id = ac.type_id
    left join (select aircraft_id, sum(2 * f * block_h) as bh from pg_temp._rot where flown group by aircraft_id) u on u.aircraft_id = ac.id
    left join pg_temp._ops ox on ox.airline_id = tm.airline_id
   where ac.world_id = p_world and ac.status in ('active', 'grounded', 'refit')
     and exists (select 1 from public.airlines a0 where a0.id = ac.airline_id and a0.first_flight_day <= p_day);


  -- 0047: delays. Each aircraft runs late by its schedule (the on-time the brand uses); a late flight runs past t hours
  -- with chance game.delay_p(t, tail), the tail longer as on-time falls. The region's rules price the hours: meals, a
  -- hotel for some, refunds for some, cash compensation by tier; crews are paid overtime. Connecting passengers on a late
  -- first flight miss past conn_buffer_h and wait for the next onward flight (recorded when sold, route_weeks.cx_wh).
  create temp table if not exists _dly (route_id uuid primary key, airline_id uuid, late numeric, long_ numeric, missed numeric,
                                        care numeric, comp numeric, refund numeric, crew numeric) on commit drop;
  truncate pg_temp._dly;
  if v_delays then
    v_mh1 := game.wparam(p_world, 'delay_meal_h_1'); v_mh2 := game.wparam(p_world, 'delay_meal_h_2'); v_mh3 := game.wparam(p_world, 'delay_meal_h_3');
    v_meal := game.wparam(p_world, 'delay_meal_inr'); v_hh := game.wparam(p_world, 'delay_hotel_h'); v_hotel := game.wparam(p_world, 'delay_hotel_inr');
    v_rh := game.wparam(p_world, 'delay_refund_h'); v_rhi := game.wparam(p_world, 'delay_refund_h_intl');
    v_h1 := game.wparam(p_world, 'delay_comp_h_1'); v_h2 := game.wparam(p_world, 'delay_comp_h_2'); v_h3 := game.wparam(p_world, 'delay_comp_h_3');
    v_ci1 := game.wparam(p_world, 'delay_comp_1_inr'); v_ci2 := game.wparam(p_world, 'delay_comp_2_inr'); v_ci3 := game.wparam(p_world, 'delay_comp_3_inr');
    v_cb1 := game.wparam(p_world, 'delay_comp_band_1'); v_cb2 := game.wparam(p_world, 'delay_comp_band_2'); v_cb3 := game.wparam(p_world, 'delay_comp_band_3');
    v_cf1 := game.wparam(p_world, 'delay_comp_fare_1'); v_cf2 := game.wparam(p_world, 'delay_comp_fare_2'); v_cf3 := game.wparam(p_world, 'delay_comp_fare_3');
    v_km1 := game.wparam(p_world, 'cancel_km_1'); v_km2 := game.wparam(p_world, 'cancel_km_2');
    v_cc1 := game.wparam(p_world, 'cancel_comp_1_inr'); v_cc2 := game.wparam(p_world, 'cancel_comp_2_inr'); v_cc3 := game.wparam(p_world, 'cancel_comp_3_inr');
    v_mis_den := game.wparam(p_world, 'misconn_denied'); v_mis_h := game.wparam(p_world, 'misconn_h');
    v_den := game.wparam(p_world, 'denied_comp_inr'); v_den_fm := game.wparam(p_world, 'denied_fare_mult');
    insert into pg_temp._dly (route_id, airline_id, late, long_, missed, care, comp, refund, crew)
    with ac as (   -- each aircraft's on-time today, as the brand counts it
      select x.aircraft_id, least(0.99, greatest(0, g.otp_base - g.otp_util_k * greatest(0,
               sum(2 * x.f * (x.block_h + x.turn_min / 60)) / max(t.day_window_h) - 0.85) / 0.15 + max(o.otp_d))) as otp
        from pg_temp._rot x join public.aircraft_types t on t.id = x.type_id join pg_temp._ops o on o.airline_id = x.airline_id
       where x.flown group by x.aircraft_id),
    rr as (        -- each aircraft on each route: flights, late flights, the tail, passengers a flight, crew cost an hour
      select x.route_id, x.airline_id, 2 * x.f as fl, 2 * x.f * (1 - a.otp) as late, m.mu,
             (x.seats_e + x.seats_b) * coalesce((p.pe + p.pb) / nullif(2 * (p.cap_e + p.cap_b), 0), 0) as pax_f,
             coalesce(p.rev / nullif(p.pe + p.pb, 0), 0) as fare,
             coalesce(x.c_crew / nullif(2 * x.f * x.block_h, 0), 0) as crew_h,
             case when x.block_h <= 2.5 then v_mh1 when x.block_h <= 5 then v_mh2 else v_mh3 end as meal_h,
             case when x.intl then v_rhi else v_rh end as ref_h,
             case when x.km <= v_km1 then v_cc1 when x.km <= v_km2 then v_cc2 else v_cc3 end as band
        from pg_temp._rot x join ac a on a.aircraft_id = x.aircraft_id join pg_temp._prod p on p.route_id = x.route_id
        cross join lateral (select v_tail * (1 + v_tail_k * greatest(0, 0.85 - a.otp) / 0.15) as mu) m
       where x.flown and x.f > 0),
    rc as (        -- what a late flight costs a passenger on average, over how late it runs
      select r.*, game.delay_p(3, r.mu) as p3, game.delay_p(v_buf, r.mu) as pmiss,
             game.delay_p(r.meal_h, r.mu) * v_meal + game.delay_p(v_hh, r.mu) * v_night * v_hotel as care_p,
             game.delay_p(r.ref_h, r.mu) * v_take * r.fare as refund_p,
             (game.delay_p(v_h1, r.mu) - game.delay_p(v_h2, r.mu)) * (v_ci1 + v_cb1 * r.band + v_cf1 * r.fare)
             + (game.delay_p(v_h2, r.mu) - game.delay_p(v_h3, r.mu)) * (v_ci2 + v_cb2 * r.band + v_cf2 * r.fare)
             + game.delay_p(v_h3, r.mu) * (v_ci3 + v_cb3 * r.band + v_cf3 * r.fare) as comp_p
        from rr r),
    rt as (        -- by route
      select route_id, (array_agg(airline_id))[1] as airline_id, sum(fl) as fl, sum(late) as late, sum(late * p3) as long_,
             sum(late * pax_f * care_p) as care, sum(late * pax_f * comp_p) as comp, sum(late * pax_f * refund_p) as refund,
             sum(late * (0.25 + mu) * crew_h * v_crew_mult) as crew,
             sum(late * pmiss) / nullif(sum(fl), 0) as miss_share,
             max(meal_h) as meal_h, max(ref_h) as ref_h, max(band) as band, max(fare) as fare
        from rc group by route_id),
    mc as (        -- half a route's connecting travellers are on their first flight; those on a late one miss
      select t.*, 0.5 * (p.pe + p.pb) * coalesce((w.bk_cx + w.bk_cxb) / nullif(w.bk_be + w.bk_l + w.bk_u + w.bk_b, 0), 0)
                  * coalesce(t.miss_share, 0) as missed,
             coalesce(w.cx_wh / nullif(w.bk_cx + w.bk_cxb, 0), 0) as wait_h
        from rt t join pg_temp._prod p on p.route_id = t.route_id
        left join public.route_weeks w on w.route_id = t.route_id and w.week = game.week_of(p_day))
    select route_id, airline_id, late, long_, missed,
           care + missed * ((wait_h >= meal_h)::int * v_meal
                            + (wait_h >= v_hh)::int * v_hotel * case when wait_h >= 12 then 1 else v_night end),
           comp + missed * case when v_mis_den >= 1 then (wait_h >= v_mis_h)::int * (v_den + v_den_fm * fare)
                                when wait_h >= v_h3 then v_ci3 + v_cb3 * band + v_cf3 * fare
                                when wait_h >= v_h2 then v_ci2 + v_cb2 * band + v_cf2 * fare
                                when wait_h >= v_h1 then v_ci1 + v_cb1 * band + v_cf1 * fare else 0 end,
           refund + missed * (wait_h >= ref_h)::int * v_take * fare,
           crew
      from mc;
  end if;

  insert into public.route_daily (route_id, game_day, airline_id, flights, seats_econ, seats_biz, pax_econ, pax_biz,
                                  spill, revenue_inr, var_cost_inr, aircraft_cost_inr, delay_inr, late_flights, long_delays, missed_cx)
  select p.route_id, p_day, p.airline_id, 2 * p.f, round(2 * p.cap_e), round(2 * p.cap_b), p.pe, p.pb, round(2 * p.spill),
         round(p.rev + p.anc),
         round(c.var + g.dist_rev_share * p.rev + g.service_inr_pax * (p.pe + p.pb) + p.anc_cost + p.sales_x
               + coalesce(dl.care + dl.comp + dl.refund + dl.crew, 0)),   -- 0047: delays and missed connections
         round(c.acx),
         round(coalesce(dl.care + dl.comp + dl.refund + dl.crew, 0)), round(coalesce(dl.late, 0), 2),
         round(coalesce(dl.long_, 0), 3), round(coalesce(dl.missed, 0), 1)
    from pg_temp._prod p
    join (select x.route_id, sum(x.c_fuel + x.c_crew + x.c_maint + x.c_airport + x.c_slots) as var,
                 -- each aircraft's holding cost, shared across its routes by the hours it flew on each
                 sum(a.fixed * 2 * x.f * x.block_h / nullif(a.bh, 0)) as acx
            from pg_temp._rot x join pg_temp._acx a on a.aircraft_id = x.aircraft_id
           where x.flown group by x.route_id) c on c.route_id = p.route_id
    left join pg_temp._dly dl on dl.route_id = p.route_id;

  -- Each aircraft's day (migration 0017): its share of its routes' revenue and of their sales and service costs (by seats
  -- it flew in each cabin), its own flying costs, and its holding cost. Idle and grounded aircraft get a row too.
  insert into public.aircraft_daily (aircraft_id, game_day, airline_id, flights, block_h, seats, pax, revenue_inr, flying_cost_inr, aircraft_cost_inr)
  select a.aircraft_id, p_day, a.airline_id, coalesce(z.flights, 0), round(a.bh, 2), coalesce(z.seats, 0), round(coalesce(z.pax, 0)),
         round(coalesce(z.rev, 0)), round(coalesce(z.cost, 0)), round(a.fixed)
    from pg_temp._acx a
    left join (select x.aircraft_id, sum(2 * x.f) as flights, round(sum(2 * x.f * (x.seats_e + x.seats_b))) as seats,
                      sum(s.e * p.pe + s.b * p.pb) as pax,
                      sum(s.e * (p.pe * p.fare_e + p.pe * p.ref * p.an_y) + s.b * p.pb * p.fare_b * (1 + g.anc_biz_share)) as rev,
                      sum(x.c_fuel + x.c_crew + x.c_maint + x.c_airport + x.c_slots
                          + s.all_ * (g.dist_rev_share * p.rev + g.service_inr_pax * (p.pe + p.pb) + p.anc_cost + p.sales_x)) as cost
                 from pg_temp._rot x
                 join pg_temp._prod p on p.route_id = x.route_id
                 cross join lateral (select coalesce(x.f * x.seats_e / nullif(p.cap_e, 0), 0) as e,
                                            coalesce(x.f * x.seats_b / nullif(p.cap_b, 0), 0) as b,
                                            coalesce(x.f * (x.seats_e + x.seats_b) / nullif(p.cap_e + p.cap_b, 0), 0) as all_) s
                where x.flown group by x.aircraft_id) z on z.aircraft_id = a.aircraft_id
   where a.airline_id is not null;

  -- 0033: compensation for today's own cancellations: a cost in the day's results (Other) and out of cash now
  create temp table if not exists _comp (airline_id uuid primary key, comp numeric) on commit drop;
  truncate pg_temp._comp;
  insert into pg_temp._comp
  select airline_id, round(sum(comp)) from (select airline_id, comp from pg_temp._prod union all select airline_id, comp from pg_temp._cxl) z
   group by airline_id having sum(comp) >= 1;
  insert into public.transactions (airline_id, game_day, kind, amount_inr, note, pnl_inr)
  select airline_id, p_day, 'cancellation', -comp, 'Compensation for cancelled flights', -comp from pg_temp._comp;
  update public.airline_finance fin set cash_inr = fin.cash_inr - c.comp from pg_temp._comp c where c.airline_id = fin.airline_id;
  -- 0047: delays and missed connections, a cost in the day's results (Other) and out of cash now
  insert into public.transactions (airline_id, game_day, kind, amount_inr, note, pnl_inr)
  select airline_id, p_day, 'delays', -round(sum(care + comp + refund + crew)), 'Delays and missed connections', -round(sum(care + comp + refund + crew))
    from pg_temp._dly group by airline_id having round(sum(care + comp + refund + crew)) >= 1;
  update public.airline_finance fin set cash_inr = fin.cash_inr - d.cost
    from (select airline_id, round(sum(care + comp + refund + crew)) as cost from pg_temp._dly group by airline_id
          having round(sum(care + comp + refund + crew)) >= 1) d
   where d.airline_id = fin.airline_id;
  -- 0033: flights sold and then taken off: today's share of the week's flights that no longer have a rotation, and the
  -- week's cuts made inside the notice (sell_week); they count as cancellations for brand
  create temp table if not exists _cut (airline_id uuid primary key, n numeric) on commit drop;
  truncate pg_temp._cut;
  insert into pg_temp._cut
  select z.airline_id, sum(z.n) from (
    select w.airline_id, greatest(0, 2 * w.trips / 7 - coalesce((select sum(2 * x.f) from pg_temp._rot x where x.route_id = w.route_id), 0)) as n
      from public.route_weeks w
     where rw.selling and w.world_id = p_world and w.week = game.week_of(p_day) and w.flown_e is not null and w.trips > 0
    union all
    select aw.airline_id, aw.cut_flights / 7 from public.airline_weeks aw join public.airlines al on al.id = aw.airline_id
     where al.world_id = p_world and aw.week = game.week_of(p_day) and aw.cut_flights > 0) z
   group by z.airline_id;

  insert into public.airline_daily (airline_id, game_day, pax, ask, rpk, rev_ticket, rev_anc, c_fuel, c_crew, c_maint,
    c_airport, c_rent, c_slots, c_dist, c_marketing, c_overhead, c_interest, c_other, c_depr, flights, cancelled, loan_repaid, refunds_inr,
    fuel_kg, hedge_inr, groundings, usd_cost_usd, usd_cost_inr, usd_hedge_inr, fx_effect_inr, c_insurance, i_cash, c_comp,
    c_delay, late_flights, long_delays, missed_cx)
  select al.id, p_day, coalesce(pr.pax, 0), coalesce(pr.ask, 0), coalesce(pr.rpk, 0),
         coalesce(pr.rev, 0), round(coalesce(pr.anc, 0)),
         round(coalesce(rc.fuel, 0)), round(coalesce(rc.crew, 0) + coalesce(fl.crew_fixed, 0) + coalesce(sal.pay, 0)), round(coalesce(rc.maint, 0) + coalesce(ox.fixed_day, 0)),
         round(coalesce(rc.airport, 0)), round(coalesce(fl.rent, 0)), round(coalesce(rc.slots, 0)),
         round(coalesce(g.dist_rev_share * pr.rev + g.service_inr_pax * pr.pax + pr.anc_cost + pr.sales_x, 0)), al.marketing_inr_day,
         -- 0029: head office grows with the fleet up to overhead_full_fleet aircraft, from overhead_min_share of the full cost
         round(g.overhead_fixed_inr_day * greatest(g.overhead_min_share, least(1, coalesce(fl.n, 0) / g.overhead_full_fleet))
               + g.overhead_aircraft_inr_day * coalesce(fl.n, 0) + g.overhead_seat_inr_day * coalesce(fl.seats, 0)
               + g.base_fixed_inr_day * (select count(*) from public.bases bs where bs.airline_id = al.id)),
         round(fin.debt_inr * g.interest_year / 364 + coalesce(fl.loan_int, 0)), coalesce(tx.other, 0), round(coalesce(fl.depr, 0)),
         coalesce(rc.flights, 0), coalesce(rc.cancelled, 0) + round(coalesce(cu.n, 0), 2), round(coalesce(fl.loan_prin, 0)), round(coalesce(pr.refund, 0)),
         round(coalesce(rc.kg, 0)), round(coalesce(rc.kg * rw.fuel_inr_kg - rc.fuel, 0)), coalesce(gr.n, 0),
         -- 0026: dollar-linked costs (rent, maintenance, dollar loan interest, depreciation), what the dollar hedge saved on the
         -- cash ones (repayments included), and what the rupee's move against the reference rate added
         round(coalesce(fl.rent_usd, 0) + coalesce(rc.maint, 0) / ox.fx + coalesce(fl.int_usd, 0) + coalesce(fl.depr_usd, 0), 2),
         round(coalesce(fl.rent, 0) + coalesce(rc.maint, 0) + coalesce(fl.int_d, 0) + coalesce(fl.depr, 0)),
         round((coalesce(fl.rent_usd, 0) + coalesce(rc.maint, 0) / ox.fx + coalesce(fl.int_usd, 0) + coalesce(fl.prin_usd, 0)) * rw.fx_inr_usd
               - (coalesce(fl.rent, 0) + coalesce(rc.maint, 0) + coalesce(fl.int_d, 0) + coalesce(fl.prin_d, 0))),
         round(coalesce(fl.rent, 0) + coalesce(rc.maint, 0) + coalesce(fl.int_d, 0) + coalesce(fl.depr, 0)
               - (coalesce(fl.rent_usd, 0) + coalesce(rc.maint, 0) / ox.fx + coalesce(fl.int_usd, 0) + coalesce(fl.depr_usd, 0)) * game.wparam(p_world, 'fx_ref_inr_usd')),
         round(coalesce(fl.ins, 0)), round(greatest(0, fin.cash_inr) * g.cash_interest_year / 364), coalesce(cp.comp, 0),
         coalesce(dy.cost, 0), round(coalesce(dy.late, 0), 2), round(coalesce(dy.long_, 0), 3), round(coalesce(dy.missed, 0), 1)
    from public.airlines al
    join public.airline_finance fin on fin.airline_id = al.id
    left join (select airline_id, sum(pe + pb) as pax, sum(2 * (cap_e + cap_b) * km) as ask,
                      sum((pe + pb) * km) as rpk, sum(rev) as rev, sum(anc) as anc, sum(anc_cost) as anc_cost, sum(refund) as refund, sum(sales_x) as sales_x
                 from (select airline_id, pe, pb, cap_e, cap_b, km, rev, anc, anc_cost, refund, sales_x from pg_temp._prod
                       union all select airline_id, 0, 0, 0, 0, 0, 0, 0, 0, refund, 0 from pg_temp._cxl) u
                group by airline_id) pr on pr.airline_id = al.id
    left join (select airline_id, sum(c_fuel) as fuel, sum(fuel_kg) as kg, sum(c_crew) as crew, sum(c_maint) as maint,
                      sum(c_airport) as airport, sum(c_slots) as slots,
                      sum(2 * f) filter (where flown) as flights, sum(2 * f) filter (where not flown) as cancelled
                 from pg_temp._rot group by airline_id) rc on rc.airline_id = al.id
    left join (select tm.airline_id, count(*) as n, sum(ac.seats_econ + ac.seats_biz) as seats,
                      sum(case tm.holding
                            when 'lease' then tm.lease_usd_month / 30.33
                            when 'wet' then tm.wet_usd_bh * greatest(g.wet_min_hours_day, coalesce(u.bh, 0))
                            else 0 end) as rent_usd,
                      sum(case tm.holding
                            when 'lease' then tm.lease_usd_month / 30.33
                            when 'wet' then tm.wet_usd_bh * greatest(g.wet_min_hours_day, coalesce(u.bh, 0))
                            else 0 end) * max(coalesce(ox.fx, rw.fx_inr_usd)) as rent,
                      sum(case when tm.holding = 'owned' then tm.price_usd * g.depreciation_year / 364 else 0 end) as depr_usd,
                      sum(case when tm.holding = 'owned' then tm.price_usd * rw.fx_inr_usd * g.depreciation_year / 364 else 0 end) as depr,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then tm.loan_usd * g.loan_rate_year / 364 else 0 end) as int_usd,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then tm.loan_usd * g.loan_rate_year / 364 else 0 end)
                        * max(coalesce(ox.fx, rw.fx_inr_usd)) as int_d,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then least(tm.loan_usd, tm.loan_pay_usd_day) else 0 end) as prin_usd,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then least(tm.loan_usd, tm.loan_pay_usd_day) else 0 end)
                        * max(coalesce(ox.fx, rw.fx_inr_usd)) as prin_d,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then tm.loan_usd * g.loan_rate_year / 364 else 0 end)
                        * max(coalesce(ox.fx, rw.fx_inr_usd))
                        + sum(case when tm.holding = 'owned' then tm.loan_inr * game.wparam(p_world, 'loan_rate_inr_year') / 364 else 0 end) as loan_int,
                      sum(case when tm.holding = 'owned' and tm.loan_usd > 0 then least(tm.loan_usd, tm.loan_pay_usd_day) else 0 end)
                        * max(coalesce(ox.fx, rw.fx_inr_usd))
                        + sum(case when tm.holding = 'owned' and tm.loan_inr > 0 then least(tm.loan_inr, tm.loan_pay_inr_day) else 0 end) as loan_prin,
                      sum(case when tm.holding = 'wet' then 0 else
                            case when rw.pilots then 0 else t.pilot_fixed_inr_day * g.pay_mult end
                            + game.cabin_crew(rw.crew_rule, ac.seats_econ + ac.seats_biz) * g.cabin_fixed_inr_day end) as crew_fixed,
                      sum(case when tm.holding = 'wet' then 0 else
                            t.price_usd_m * 1e6 * rw.fx_inr_usd * greatest(0.4, 1 - g.depreciation_year * greatest(0, p_day - ac.built_day) / 364.0)
                            * g.insurance_year / 364 end) as ins
                 from public.aircraft ac
                 join public.aircraft_terms tm on tm.aircraft_id = ac.id
                 join public.aircraft_types t on t.id = ac.type_id
                 left join (select aircraft_id, sum(2 * f * block_h) as bh from pg_temp._rot where flown group by aircraft_id) u
                        on u.aircraft_id = ac.id
                 left join pg_temp._ops ox on ox.airline_id = tm.airline_id
                where ac.world_id = p_world and ac.status in ('active', 'grounded', 'refit')
                group by tm.airline_id) fl on fl.airline_id = al.id
    left join (select ap.airline_id,   -- pilot salaries: market pay x the airline's pay level; foreign captains at their own rate
                      sum(pm.pay_index * ((ap.captains - ap.expats) * pf.pay_c_inr_day * pfin.pilot_pay
                                          + ap.expats * pf.pay_c_inr_day * game.param('pilot_expat_mult')
                                          + ap.fos * pf.pay_f_inr_day * pfin.pilot_pay)) * g.pay_mult as pay
                 from public.airline_pilots ap
                 join public.airline_finance pfin on pfin.airline_id = ap.airline_id
                 join public.pilot_families pf on pf.id = ap.family
                 join public.pilot_market pm on pm.world_id = p_world and pm.family = ap.family
                where rw.pilots
                group by ap.airline_id) sal on sal.airline_id = al.id
    left join (select airline_id, -sum(pnl_inr) as other from public.transactions where game_day = p_day group by airline_id) tx
           on tx.airline_id = al.id
    left join pg_temp._ops ox on ox.airline_id = al.id
    left join (select airline_id, count(*) as n from public.aircraft where world_id = p_world and grounded_day = p_day group by airline_id) gr
           on gr.airline_id = al.id
    left join pg_temp._comp cp on cp.airline_id = al.id
    left join pg_temp._cut cu on cu.airline_id = al.id
    left join (select airline_id, round(sum(care + comp + refund + crew)) as cost, sum(late) as late, sum(long_) as long_, sum(missed) as missed
                 from pg_temp._dly group by airline_id) dy on dy.airline_id = al.id   -- 0047
   where al.world_id = p_world and al.status = 'active' and al.first_flight_day <= p_day;

  update public.airline_finance fin
     set cash_inr = fin.cash_inr + case when rw.selling then -d.refunds_inr else d.rev_ticket end + d.rev_anc - (d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent
                    + d.c_slots + d.c_dist + d.c_marketing + d.c_overhead + d.c_interest + d.loan_repaid + d.c_insurance) + d.i_cash
    from public.airline_daily d join public.airlines al on al.id = d.airline_id
   where d.airline_id = fin.airline_id and d.game_day = p_day and al.world_id = p_world;

  update public.aircraft_terms tm set loan_usd = tm.loan_usd - least(tm.loan_usd, tm.loan_pay_usd_day)
    from public.aircraft ac join public.airlines al on al.id = ac.airline_id and al.status = 'active'
   where ac.id = tm.aircraft_id and ac.world_id = p_world and ac.status in ('active', 'grounded', 'refit')
     and tm.holding = 'owned' and tm.loan_usd > 0;
  update public.aircraft_terms tm set loan_inr = tm.loan_inr - least(tm.loan_inr, tm.loan_pay_inr_day)   -- 0026: rupee loans
    from public.aircraft ac join public.airlines al on al.id = ac.airline_id and al.status = 'active'
   where ac.id = tm.aircraft_id and ac.world_id = p_world and ac.status in ('active', 'grounded', 'refit')
     and tm.holding = 'owned' and tm.loan_inr > 0;

  -- punctuality: tight schedules run late. Brand drifts toward a target built from punctuality,
  -- cancellations, cabin comfort and marketing per passenger.
  update public.airlines al set otp = round((1 - g.otp_smooth) * al.otp + g.otp_smooth * least(0.99, greatest(0, s.otp)), 4)
    from (select u.airline_id, sum(u.fl * (g.otp_base - g.otp_util_k * greatest(0, u.util - 0.85) / 0.15)) / sum(u.fl)
                 + coalesce(max(o.otp_d), 0) as otp
            from (select x.airline_id, x.aircraft_id, sum(2 * x.f) as fl,
                         sum(2 * x.f * (x.block_h + x.turn_min / 60)) / max(t.day_window_h) as util
                    from pg_temp._rot x join public.aircraft_types t on t.id = x.type_id
                   where x.flown group by x.airline_id, x.aircraft_id) u
            left join pg_temp._ops o on o.airline_id = u.airline_id
           group by u.airline_id) s
   where al.id = s.airline_id;

  update public.airlines al
     set brand_day = (   -- 0047: today's target; brand moves toward its smoothed value below, faster down than up
           50 + coalesce((select o.brand_d from pg_temp._ops o where o.airline_id = al.id), 0)
              + g.brand_otp_k * (al.otp - g.brand_otp_ref)
              - g.brand_cancel_k * coalesce(d.cancelled / nullif(d.flights + d.cancelled, 0), 0)
              + g.brand_comfort_k * (coalesce(c.comf, g.brand_comfort_ref) - g.brand_comfort_ref)
              + g.brand_mkt_max * (1 - exp(-al.marketing_inr_day / (g.brand_mkt_inr_pax * greatest(d.pax, g.brand_mkt_min_pax))))
              - v_long_k * coalesce(d.long_delays / nullif(d.flights, 0), 0)   -- 0047: flights more than 3 hours late
              - v_miss_k * coalesce(d.missed_cx / nullif(d.pax, 0), 0))        -- 0047: passengers who missed a connection
    from public.airline_daily d
    left join (select airline_id, sum(cap_e * comf_e) / nullif(sum(cap_e), 0) as comf from pg_temp._prod group by airline_id) c
           on c.airline_id = d.airline_id
   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';
  update public.airlines al
     set brand_target = coalesce(al.brand_target, al.brand) + v_tsm * (al.brand_day - coalesce(al.brand_target, al.brand))   -- 0048: starts at the brand
    from public.airline_daily d
   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';
  update public.airlines al
     set brand = round(least(100, greatest(0, al.brand
                   + case when al.brand_target < al.brand then v_down else v_up end * (al.brand_target - al.brand))), 2)
    from public.airline_daily d
   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';

  delete from public.route_daily rd using public.airlines al
   where al.id = rd.airline_id and al.world_id = p_world and rd.game_day <= p_day - g.route_keep_days::int;
  delete from public.aircraft_daily ad using public.airlines al
   where al.id = ad.airline_id and al.world_id = p_world and ad.game_day <= p_day - g.route_keep_days::int;
end $function$;
