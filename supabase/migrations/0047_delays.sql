-- Migration 0047: brand that falls fast and rebuilds slowly, delay costs by region, missed connections
-- (owner, 1 Dec 2026; playtest findings 2 and 3; spec 14.38).
--
-- Every airline, computer-run ones too. Nothing here picks a flight: each route's late flights are its flights times
-- (1 - the on-time of the aircraft flying it), the same on-time the brand already uses. A late flight runs past t hours
-- with chance exp(-(t - 0.25) / tail); the tail grows as on-time falls (delay_tail_h, delay_tail_k). Each region's rules
-- price the hours: meals, a hotel for some, refunds for some, cash compensation; crews are paid overtime. Connecting
-- passengers on a late first flight miss past the spare time in the connection (conn_buffer_h) and wait for the next
-- onward flight (its frequency, recorded when the seats were sold): rebooked, fed, put up, refunded or compensated by
-- the region's rules. A missed connection in India pays the denied-boarding compensation once 3 hours late (DGCA CAR
-- Section 3 Series M Part IV, 3.2.3). Brand: falls at brand_drift_down, rebuilds at brand_drift_up; long delays and
-- missed connections lower its target. Brand moves toward a smoothed target (about a 10-day average): with a target that
-- jumps on a day with a cancellation, a fast fall and slow rise would otherwise ratchet brand down for good (the first
-- season run showed players' brand at 40 instead of 54). The cost is one line, Delays and missed connections (Other in
-- the totals).

-- ---------- game values (G) ----------
insert into public.game_params (key, num, note) values
('delays_on', 1, '1: delays cost money and connections can be missed (0047)'),
('delay_tail_h', 0.9, 'a late flight runs past t hours with chance exp(-(t - 0.25) / tail): the tail at 85% on-time'),
('delay_tail_k', 0.5, 'the tail grows by this share for each 15 points of on-time below 85%'),
('delay_night_share', 0.3, 'share of passengers delayed past the region''s hotel hours who need a night'),
('delay_refund_take', 0.25, 'share of passengers delayed past the region''s refund hours who take the refund'),
('delay_crew_mult', 1.5, 'crews are paid this multiple of their hourly cost for each hour of delay'),
('conn_buffer_h', 1.25, 'a connection is missed when the first flight runs later than this'),
('conn_day_h', 18, 'hours a day an onward route''s flights are spread over (the wait for the next one)'),
('brand_drift_up', 0.015, 'share of the gap to its target that brand closes each day when rising (half in about 6.5 weeks)'),
('brand_drift_down', 0.04, 'share of the gap to its target that brand closes each day when falling (half in about 2.5 weeks)'),
('brand_target_smooth', 0.1, 'weight of today in the brand target (about a 10-day average), so one bad day does not ratchet brand down'),
('brand_long_k', 300, 'brand points lost per unit share of flights more than 3 hours late'),
('brand_miss_k', 300, 'brand points lost per unit share of passengers who miss a connection'),
-- the region values below, India's as the default
('delay_meal_h_1', 2, 'meals from this many hours late: flights up to 2.5 block hours'),
('delay_meal_h_2', 3, 'meals from this many hours late: flights of 2.5 to 5 block hours'),
('delay_meal_h_3', 4, 'meals from this many hours late: longer flights'),
('delay_meal_inr', 300, 'meals and refreshments, a passenger'),
('delay_hotel_h', 6, 'past this many hours late some passengers need a night (all after a missed last flight)'),
('delay_hotel_inr', 3000, 'a night with transfers, a passenger'),
('delay_refund_h', 6, 'past this many hours late passengers may take a refund'),
('delay_refund_h_intl', 6, 'the same on international routes'),
('delay_comp_h_1', 99, 'cash compensation, first tier: hours late (99: none)'),
('delay_comp_h_2', 99, 'second tier'), ('delay_comp_h_3', 99, 'third tier'),
('delay_comp_1_inr', 0, 'first tier: a fixed amount'), ('delay_comp_2_inr', 0, ''), ('delay_comp_3_inr', 0, ''),
('delay_comp_band_1', 0, 'first tier: times the region''s cancellation compensation for the distance'), ('delay_comp_band_2', 0, ''), ('delay_comp_band_3', 0, ''),
('delay_comp_fare_1', 0, 'first tier: share of the fare'), ('delay_comp_fare_2', 0, ''), ('delay_comp_fare_3', 0, ''),
('misconn_denied', 1, '1: a missed connection pays the region''s denied-boarding compensation once misconn_h late (India)'),
('misconn_h', 3, 'hours late at the destination from which a missed connection pays the denied-boarding compensation')
on conflict (key) do nothing;

-- ---------- the regions ----------
-- Delay rules by region, consistent with each region's cancellation and denied-boarding rules of 0033 and 0038 (same law,
-- same bands). Rupees at the game's reference rates ($1 = Rs 90, EUR 1 = Rs 100, CAD 1 = Rs 65, 1 SDR = Rs 123,
-- CNY 1 = Rs 12.5, THB 1 = Rs 2.6). Sources and judgement calls: spec 14.38.
update public.world_options set vals = world_options.vals || v.vals::jsonb
  from (values
    ('india',          '{"delay_meal_h_1": 2, "delay_meal_h_2": 3, "delay_meal_h_3": 4, "delay_meal_inr": 300, "delay_hotel_h": 6, "delay_hotel_inr": 3000, "delay_refund_h": 6, "delay_refund_h_intl": 6, "delay_comp_h_1": 99, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 0, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 1, "misconn_h": 3}'),
    ('europe',         '{"delay_meal_h_1": 2, "delay_meal_h_2": 3, "delay_meal_h_3": 4, "delay_meal_inr": 1500, "delay_hotel_h": 5, "delay_hotel_inr": 10000, "delay_refund_h": 5, "delay_refund_h_intl": 5, "delay_comp_h_1": 3, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 0, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 1, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('usa',            '{"delay_meal_h_1": 3, "delay_meal_h_2": 3, "delay_meal_h_3": 3, "delay_meal_inr": 1350, "delay_hotel_h": 6, "delay_hotel_inr": 13500, "delay_refund_h": 3, "delay_refund_h_intl": 6, "delay_comp_h_1": 99, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 0, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('canada',         '{"delay_meal_h_1": 2, "delay_meal_h_2": 2, "delay_meal_h_3": 2, "delay_meal_inr": 1000, "delay_hotel_h": 6, "delay_hotel_inr": 9750, "delay_refund_h": 3, "delay_refund_h_intl": 3, "delay_comp_h_1": 3, "delay_comp_h_2": 6, "delay_comp_h_3": 9, "delay_comp_1_inr": 26000, "delay_comp_2_inr": 45500, "delay_comp_3_inr": 65000, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('middle_east',    '{"delay_meal_h_1": 3, "delay_meal_h_2": 3, "delay_meal_h_3": 3, "delay_meal_inr": 1000, "delay_hotel_h": 6, "delay_hotel_inr": 9000, "delay_refund_h": 2, "delay_refund_h_intl": 2, "delay_comp_h_1": 3, "delay_comp_h_2": 6, "delay_comp_h_3": 99, "delay_comp_1_inr": 6150, "delay_comp_2_inr": 18450, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('china',          '{"delay_meal_h_1": 2, "delay_meal_h_2": 2, "delay_meal_h_3": 2, "delay_meal_inr": 500, "delay_hotel_h": 6, "delay_hotel_inr": 4000, "delay_refund_h": 4, "delay_refund_h_intl": 4, "delay_comp_h_1": 4, "delay_comp_h_2": 8, "delay_comp_h_3": 99, "delay_comp_1_inr": 2500, "delay_comp_2_inr": 5000, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('africa',         '{"delay_meal_h_1": 2, "delay_meal_h_2": 2, "delay_meal_h_3": 2, "delay_meal_inr": 500, "delay_hotel_h": 6, "delay_hotel_inr": 6000, "delay_refund_h": 3, "delay_refund_h_intl": 3, "delay_comp_h_1": 6, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 0, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0.25, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('south_america',  '{"delay_meal_h_1": 2, "delay_meal_h_2": 2, "delay_meal_h_3": 2, "delay_meal_inr": 700, "delay_hotel_h": 4, "delay_hotel_inr": 5000, "delay_refund_h": 4, "delay_refund_h_intl": 4, "delay_comp_h_1": 99, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 0, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}'),
    ('southeast_asia', '{"delay_meal_h_1": 2, "delay_meal_h_2": 2, "delay_meal_h_3": 2, "delay_meal_inr": 600, "delay_hotel_h": 5, "delay_hotel_inr": 4000, "delay_refund_h": 3, "delay_refund_h_intl": 5, "delay_comp_h_1": 5, "delay_comp_h_2": 99, "delay_comp_h_3": 99, "delay_comp_1_inr": 3000, "delay_comp_2_inr": 0, "delay_comp_3_inr": 0, "delay_comp_band_1": 0, "delay_comp_band_2": 0, "delay_comp_band_3": 0, "delay_comp_fare_1": 0, "delay_comp_fare_2": 0, "delay_comp_fare_3": 0, "misconn_denied": 0, "misconn_h": 3}')
  ) v(opt, vals)
 where world_options.setting = 'region' and world_options.option = v.opt;

-- every world already made gets its region's delay values, fixed like its other rules
insert into public.world_params (world_id, key, num, public)
select w.id, e.key, e.value::numeric, true
  from public.worlds w, public.world_options o, jsonb_each_text(o.vals) e
 where o.setting = 'region' and o.option = coalesce(w.rules ->> 'region', 'india')
   and (e.key like 'delay\_%' or e.key like 'misconn\_%')
on conflict (world_id, key) do nothing;

-- ---------- tables ----------
alter table public.airline_daily add column if not exists c_delay numeric not null default 0,   -- also inside c_other
  add column if not exists late_flights numeric not null default 0,
  add column if not exists long_delays numeric not null default 0,    -- flights more than 3 hours late
  add column if not exists missed_cx numeric not null default 0;     -- passengers who missed a connection
alter table public.route_daily add column if not exists delay_inr numeric not null default 0,   -- also inside var_cost_inr
  add column if not exists late_flights numeric not null default 0,
  add column if not exists long_delays numeric not null default 0,
  add column if not exists missed_cx numeric not null default 0;
alter table public.route_weeks add column if not exists cx_wh numeric not null default 0;   -- connecting travellers x hours to their next onward flight
alter table public.airlines add column if not exists brand_target numeric,   -- where brand is heading: the day's target, smoothed
  add column if not exists brand_day numeric;                                    -- today's target

-- ---------- helpers ----------
-- the chance a late flight is still late t hours after its time (late means more than 15 minutes)
create or replace function game.delay_p(p_t numeric, p_mu numeric) returns numeric
  language sql immutable set search_path to '' as $$
  select case when p_t >= 99 or coalesce(p_mu, 0) <= 0 then 0 else exp(-greatest(0, p_t - 0.25) / p_mu) end
$$;
-- hours to the next flight on a route flying p_trips round trips a week (each way)
create or replace function game.conn_wait_h(p_trips numeric) returns numeric
  language sql stable set search_path to '' as $$
  select case when coalesce(p_trips, 0) <= 0 then 0
              when p_trips / 7.0 >= 2 then game.param('conn_day_h') / (p_trips / 7.0)
              else 24 / (p_trips / 7.0) end
$$;
-- how delay costs grow with lateness: late share times the tail (for the Ops preview's estimate)
create or replace function game.delay_scale(p_otp numeric) returns numeric
  language sql stable set search_path to '' as $$
  select (1 - least(0.99, greatest(0, p_otp))) * (1 + game.param('delay_tail_k') * greatest(0, 0.85 - p_otp) / 0.15)
$$;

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
     set brand_target = coalesce(al.brand_target, al.brand_day) + v_tsm * (al.brand_day - coalesce(al.brand_target, al.brand_day))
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

-- game.sell_book
CREATE OR REPLACE FUNCTION game.sell_book(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
-- Selling, stage 5 of 8: seats and bookings (0043: moved here unchanged; called in order by its parent)
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0039: seats. Each route's seats go to its own travellers and its connections in proportion; connections first within
  -- conn_share of the seats. A connection gets what both its routes can give it; its own travellers then get the rest.
  drop table if exists pg_temp._lg;
  create temp table _lg on commit drop as
  with cl as (
    select v.r as route_id, d.week, sum(d.dbe + d.dl + d.du) as ce_d, sum(d.dbb) as cb_d
      from pg_temp._cd d cross join lateral (values (d.r1), (d.r2)) v(r) group by v.r, d.week)
  select z.route_id, z.week, z.room_e, z.room_b,
         greatest(0, z.cshare * z.se * (1 + z.ob * z.ns) - z.sold_cx) as croom,
         d.d_be, d.d_bb, d.d_l, d.d_u,
         g.biz_downgrade_share * greatest(d.d_bb - z.room_b, 0) as dg0,
         coalesce(cl.ce_d, 0) as ce_d, coalesce(cl.cb_d, 0) as cb_d,
         1::float8 as fce, 1::float8 as fcb, 0::float8 as a_e, 0::float8 as a_b
    from pg_temp._sell z
    join pg_temp._dem d on d.route_id = z.route_id and d.week = z.week
    left join cl on cl.route_id = z.route_id and cl.week = z.week;
  update pg_temp._lg l set
    fce = case when ce_d > 0 then least(1, croom / ce_d) * least(1, room_e / nullif(d_be + dg0 + d_l + d_u + ce_d * least(1, croom / ce_d), 0)) else 1 end,
    fcb = case when cb_d > 0 then least(1, room_b / nullif(d_bb + cb_d, 0)) else 1 end;
  update pg_temp._cd d set fe = least(l1.fce, l2.fce), fb = least(l1.fcb, l2.fcb)
    from pg_temp._lg l1, pg_temp._lg l2
   where l1.route_id = d.r1 and l1.week = d.week and l2.route_id = d.r2 and l2.week = d.week;
  update pg_temp._lg l set a_e = x.ae, a_b = x.abz
    from (select v.r, d.week, sum((d.dbe + d.dl + d.du) * d.fe) as ae, sum(d.dbb * d.fb) as abz
            from pg_temp._cd d cross join lateral (values (d.r1), (d.r2)) v(r) group by v.r, d.week) x
   where x.r = l.route_id and x.week = l.week;

  -- business cabin first (after its connections); part of its overflow takes economy on the same airline
  with bz as (
    select l.route_id, l.week, l.d_be, l.d_l, l.d_u, l.d_bb, l.a_e,
           least(l.d_bb, greatest(0, l.room_b - l.a_b)) as got_b,
           g.biz_downgrade_share * greatest(l.d_bb - least(l.d_bb, greatest(0, l.room_b - l.a_b)), 0) as dg,
           greatest(0, l.room_e - l.a_e) as re
      from pg_temp._lg l)
  update pg_temp._sell z
     set got_b = bz.got_b,
         got_be = (bz.d_be + bz.dg) * e.fac, got_l = bz.d_l * e.fac, got_u = bz.d_u * e.fac,
         lost = (bz.d_bb - bz.got_b - bz.dg) + (bz.d_be + bz.dg + bz.d_l + bz.d_u) * (1 - e.fac),
         fac = e.fac, dg = bz.dg,
         disp = case when bz.a_e > 0 and bz.d_be + bz.dg + bz.d_l + bz.d_u > bz.re
                     then least(bz.d_be + bz.dg + bz.d_l + bz.d_u - bz.re, bz.a_e) else 0 end
    from bz cross join lateral (select case when bz.d_be + bz.dg + bz.d_l + bz.d_u > bz.re
                                            then bz.re / (bz.d_be + bz.dg + bz.d_l + bz.d_u) else 1 end as fac) e
   where bz.route_id = z.route_id and bz.week = z.week;

  -- 0039: travellers turned away by a full nonstop choose again among the connections on their market (and the airlines
  -- outside the world), in the seats the connections' routes still have
  drop table if exists pg_temp._rc;
  create temp table _rc on commit drop as
  with lost as (
    select z.a, z.b, z.week, sum((d.d_be + z.dg) * (1 - z.fac)) as lbe, sum(d.d_l * (1 - z.fac)) as ll, sum(d.d_u * (1 - z.fac)) as lu
      from pg_temp._sell z join pg_temp._dem d on d.route_id = z.route_id and d.week = z.week
     where z.fac < 0.999
     group by z.a, z.b, z.week),
  sx as (
    select d.a, d.b, d.week, sum(d.xb_e) as sb, sum(d.xl) as sl, sum(d.xu) as su from pg_temp._cd d group by d.a, d.b, d.week),
  so as (
    select s.a, s.b, s.week, s.sb + coalesce(o.xb, 0) as sb, s.sl + coalesce(o.xl, 0) as sl, s.su + coalesce(o.xu, 0) as su
      from sx s left join pg_temp._ox o on o.a = s.a and o.b = s.b and o.week = s.week)
  select d.r1, d.r2, d.week,
         lo.lbe * d.xb_e * game.sell_k(so.sb, g.nest_lambda) as rbe, lo.ll * d.xl * game.sell_k(so.sl, g.nest_lambda) as rl,
         lo.lu * d.xu * game.sell_k(so.su, g.nest_lambda) as ru, 0::float8 as fr
    from pg_temp._cd d
    join lost lo on lo.a = d.a and lo.b = d.b and lo.week = d.week
    join so on so.a = d.a and so.b = d.b and so.week = d.week
   where g.conn_recapture > 0;
  with left_ as (
    select l.route_id, l.week,
           greatest(0, least(l.room_e - l.a_e - z.got_be - z.got_l - z.got_u, l.croom - l.a_e)) as lo
      from pg_temp._lg l join pg_temp._sell z on z.route_id = l.route_id and z.week = l.week),
  need as (
    select v.r, r.week, sum(r.rbe + r.rl + r.ru) as nd from pg_temp._rc r cross join lateral (values (r.r1), (r.r2)) v(r) group by v.r, r.week),
  f as (
    select n.r, n.week, case when n.nd > 0 then least(1, lf.lo / n.nd) else 1 end as f
      from need n join left_ lf on lf.route_id = n.r and lf.week = n.week)
  update pg_temp._rc r set fr = least(f1.f, f2.f)
    from f f1, f f2 where f1.r = r.r1 and f1.week = r.week and f2.r = r.r2 and f2.week = r.week;

  -- what each route carries for connections this week: travellers by type, its part of their fares, and the locals its
  -- connections left without a seat
  drop table if exists pg_temp._cl;
  create temp table _cl on commit drop as
  with t as (
    select d.r1 as route_id, d.week, d.dbe * d.fe as cbe, d.dl * d.fe as cl, d.du * d.fe as cu, d.dbb * d.fb as cb, d.pe1 as pe, d.pb1 as pb, d.r2 as other from pg_temp._cd d
    union all
    select d.r2, d.week, d.dbe * d.fe, d.dl * d.fe, d.du * d.fe, d.dbb * d.fb, d.pe2, d.pb2, d.r1 from pg_temp._cd d
    union all
    select r.r1, r.week, r.rbe * r.fr, r.rl * r.fr, r.ru * r.fr, 0, d.pe1, null, r.r2 from pg_temp._rc r join pg_temp._cd d on d.r1 = r.r1 and d.r2 = r.r2 and d.week = r.week
    union all
    select r.r2, r.week, r.rbe * r.fr, r.rl * r.fr, r.ru * r.fr, 0, d.pe2, null, r.r1 from pg_temp._rc r join pg_temp._cd d on d.r1 = r.r1 and d.r2 = r.r2 and d.week = r.week)
  select t.route_id, t.week, sum(t.cbe) as cbe, sum(t.cl) as cl, sum(t.cu) as cu, sum(t.cb) as cb,
         sum((t.cbe + t.cl + t.cu) * t.pe) as rev_e, sum(t.cb * coalesce(t.pb, 0)) as rev_b,
         -- 0047: hours each connecting traveller would wait for the next flight on their other route
         sum((t.cbe + t.cl + t.cu + t.cb) * game.conn_wait_h(o.trips)) as cwh
    from t left join public.route_weeks o on o.route_id = t.other and o.week = t.week
   group by t.route_id, t.week;

  update public.route_weeks x
     set price_e = z.pe, price_b = case when z.sb > 0 then z.pb end, adj_e = z.adj_e, adj_b = z.adj_b, strategy = z.strategy,
         bk_be = x.bk_be + z.got_be + coalesce(c.cbe, 0), bk_l = x.bk_l + z.got_l + coalesce(c.cl, 0),
         bk_u = x.bk_u + z.got_u + coalesce(c.cu, 0), bk_b = x.bk_b + z.got_b + coalesce(c.cb, 0),
         rev_e = x.rev_e + ((z.got_be + z.got_l + z.got_u) * z.pe + coalesce(c.rev_e, 0)) * z.fxm,
         rev_b = x.rev_b + (z.got_b * z.pb + coalesce(c.rev_b, 0)) * z.fxm,
         sold_wk = z.got_be + z.got_l + z.got_u + z.got_b + coalesce(c.cbe + c.cl + c.cu + c.cb, 0), spill = x.spill + z.lost,
         bk_cx = x.bk_cx + coalesce(c.cbe + c.cl + c.cu, 0), bk_cxb = x.bk_cxb + coalesce(c.cb, 0),
         rev_cx = x.rev_cx + coalesce(c.rev_e + c.rev_b, 0) * z.fxm, disp = x.disp + z.disp,
         cx_wh = x.cx_wh + coalesce(c.cwh, 0)   -- 0047
    from pg_temp._sell z left join pg_temp._cl c on c.route_id = z.route_id and c.week = z.week
   where x.route_id = z.route_id and x.week = z.week;
  -- weeks with no seats on sale this week sold nothing
  update public.route_weeks x set sold_wk = 0
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null and x.sold_wk <> 0
     and not exists (select 1 from pg_temp._sell z where z.route_id = x.route_id and z.week = x.week);
  insert into pg_temp._money (airline_id, sales)
  select z.airline_id, 2 * sum((((z.got_be + z.got_l + z.got_u) * z.pe + z.got_b * z.pb) + coalesce(c.rev_e + c.rev_b, 0)) * z.fxm)
    from pg_temp._sell z left join pg_temp._cl c on c.route_id = z.route_id and c.week = z.week
   group by z.airline_id;

end $function$;

-- public.ops_preview
CREATE OR REPLACE FUNCTION public.ops_preview(p_airline uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ra public.airlines%rowtype; rw public.worlds%rowtype; ao public.airline_ops%rowtype;
  cp public.maint_plans%rowtype; cs public.op_styles%rowtype;
  v_day int; v_n int; v_age numeric; v_gq numeric; v_floor numeric := game.param('turn_floor_min');
  v_plans jsonb; v_styles jsonb; v_hedges jsonb; v_usd jsonb;
  v_dly numeric;   -- 0047: delays and missed connections a week, last 4 weeks
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then
    raise exception 'This is not your airline';
  end if;
  select * into rw from public.worlds where id = ra.world_id;
  select * into ao from public.airline_ops where airline_id = p_airline;
  select * into cp from public.maint_plans where key = ao.maint_plan;
  select * into cs from public.op_styles where key = ao.op_style;
  v_day := greatest(rw.game_day, 1);
  v_dly := (select coalesce(sum(d.c_delay), 0) / 4 from public.airline_daily d where d.airline_id = p_airline and d.game_day > v_day - 28);
  select count(*), coalesce(avg(greatest(0, v_day - ac.built_day) / 364.0), 0) into v_n, v_age
    from public.aircraft ac join public.aircraft_terms tm on tm.aircraft_id = ac.id
   where ac.airline_id = p_airline and ac.status in ('active', 'grounded', 'refit') and tm.holding <> 'wet';
  -- technical groundings a quarter at today's ages, before the strategy
  v_gq := v_n * game.wparam(ra.world_id, 'ground_prob_day') * (1 + game.wparam(ra.world_id, 'ground_age_k') * v_age) * 91;

  select jsonb_agg(jsonb_build_object(
           'key', mp.key, 'cost_week', round(coalesce(x.v, 0) * mp.rate_mult * cs.hour_cost_mult + mp.fixed_inr_week),
           'fixed_week', mp.fixed_inr_week, 'groundings_qtr', round(v_gq * mp.ground_mult, 1),
           'days_qtr', round(v_gq * mp.ground_mult * (game.wparam(ra.world_id, 'ground_days_min') + game.wparam(ra.world_id, 'ground_days_max')) / 2 * mp.ground_len_mult, 1),
           'otp_delta', mp.otp_delta, 'lock_weeks', mp.lock_weeks, 'setup_inr', mp.setup_inr, 'setup_weeks', mp.setup_weeks)
         order by mp.sort) into v_plans
    from public.maint_plans mp
    left join lateral (select sum(r.trips * 2 * (r.fh * r.maint_usd_fh + r.maint_usd_cycle) * (1 + mp.age_k * r.age_y)) * rw.fx_inr_usd as v
                         from game.ops_rows(p_airline, v_day, rw.crew_rule) r where not r.wet) x on true;

  select jsonb_agg(jsonb_build_object(
           'key', s.key, 'fuel_kg_week', round(coalesce(f.kg, 0) * s.fuel_mult),
           'fuel_week', round(coalesce(f.kg, 0) * s.fuel_mult * rw.fuel_inr_kg),
           'other_week', round(coalesce(f.hours_cost, 0) * (s.hour_cost_mult - 1) + s.allowance_inr_turn * coalesce(f.deps, 0)),
           'trips_week', coalesce(f.trips, 0), 'trips_fit', coalesce(c.fit, 0), 'over', coalesce(c.over, 0),
           -- 0045: on-time from the schedules this style gives (as the day engine counts it), and the aircraft it pushes over
           'otp', round(least(0.99, greatest(0, coalesce(c.otp_sched + cp.otp_delta + s.otp_delta,
                                                          ra.otp - cs.otp_delta + s.otp_delta))), 3),
           'over_list', coalesce(c.over_list, '[]'::jsonb),
           -- 0047: delay costs a week at this style's on-time, scaled from the last 4 weeks' (an estimate)
           'delay_week', round(v_dly * game.delay_scale(least(0.99, greatest(0, coalesce(c.otp_sched + cp.otp_delta + s.otp_delta,
                                                                                          ra.otp - cs.otp_delta + s.otp_delta))))
                               / nullif(game.delay_scale(ra.otp), 0)),
           'brand_delta', s.brand_delta)
         order by s.sort) into v_styles
    from public.op_styles s
    left join lateral (
      select sum(r.trips * 2 * r.fuel_kg) as kg, sum(r.trips) as trips,
             sum(r.trips * 2) filter (where not r.wet) as deps,
             sum(r.trips * 2 * r.block_h * r.crew_inr_bh) filter (where not r.wet)
               + sum(r.trips * 2 * (r.fh * r.maint_usd_fh + r.maint_usd_cycle) * cp.rate_mult * (1 + cp.age_k * r.age_y) * rw.fx_inr_usd)
                   filter (where not r.wet) as hours_cost
        from game.ops_rows(p_airline, v_day, rw.crew_rule) r) f on true
    left join lateral (
      select sum(floor(7 * a.window_h / (a.h / a.trips)))::int as fit, count(*) filter (where a.h > 7 * a.window_h)::int as over,
             sum(2 * a.trips * (game.param('otp_base') - game.param('otp_util_k') * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15))
               / nullif(sum(2 * a.trips), 0) as otp_sched,
             jsonb_agg(jsonb_build_object('aircraft_id', a.aircraft_id, 'reg', ac.reg, 'hours', round(a.h, 1), 'window', round(7 * a.window_h),
                                          'otp', round(least(0.99, greatest(0, game.param('otp_base') - game.param('otp_util_k')
                                                   * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15 + cp.otp_delta + s.otp_delta)), 3))
                       order by a.h / a.window_h desc) filter (where a.h > 7 * a.window_h) as over_list
        from (select r.aircraft_id, max(r.window_h) as window_h, sum(r.trips) as trips,
                     sum(r.trips * 2 * (r.block_h + greatest(v_floor, r.turn_min + s.turn_delta_min) / 60)) as h
                from game.ops_rows(p_airline, v_day, rw.crew_rule) r group by r.aircraft_id) a
        join public.aircraft ac on ac.id = a.aircraft_id
       where a.trips > 0) c on true;

  select coalesce(jsonb_agg(jsonb_build_object('week', fh.week, 'share', fh.share, 'price', fh.price_inr_kg) order by fh.week), '[]'::jsonb)
    into v_hedges from public.fuel_hedges fh where fh.airline_id = p_airline;
  -- 0026: dollar hedging: this week's dollar costs, what is bought, and the rate
  select jsonb_build_object(
           'share', ao.usd_hedge_share, 'rate', rw.fx_inr_usd, 'ref', game.wparam(rw.id, 'fx_ref_inr_usd'),
           'premium', game.param('usd_hedge_premium'), 'step', game.param('usd_hedge_step'), 'max', game.param('usd_hedge_max'),
           'expected', game.fx_expect(rw.id, game.param('hedge_lead_weeks')::int * 7),
           'lock', round(case when game.param('hedge_expected') >= 1 then game.fx_expect(rw.id, game.param('hedge_lead_weeks')::int * 7) else rw.fx_inr_usd end
                         * (1 + game.param('usd_hedge_premium')), 3),
           'week_usd', coalesce((select sum(d.usd_cost_usd) from public.airline_daily d
                                  where d.airline_id = p_airline and d.game_day > rw.game_day - 7), 0),
           'bought', coalesce((select jsonb_agg(jsonb_build_object('week', uh.week, 'share', uh.share, 'rate', uh.rate_inr_usd) order by uh.week)
                                 from public.usd_hedges uh where uh.airline_id = p_airline), '[]'::jsonb))
    into v_usd;

  return jsonb_build_object(
    'day', v_day, 'aircraft', v_n, 'avg_age', round(v_age, 1),
    'plan', ao.maint_plan, 'plan_next', ao.maint_next, 'plan_next_day', ao.maint_next_day, 'locked_until', ao.maint_locked_until,
    'style', ao.op_style, 'hedge_share', ao.hedge_share,
    'fuel_price', rw.fuel_inr_kg, 'fuel_normal', rw.fuel_walk, 'hedge_premium', game.param('hedge_premium'),
    'fuel_expected', game.fuel_expect(rw.id, game.param('hedge_lead_weeks')::int * 7),
    'fuel_lock', round(case when game.param('hedge_expected') >= 1 then game.fuel_expect(rw.id, game.param('hedge_lead_weeks')::int * 7) else rw.fuel_inr_kg end
                       * (1 + game.param('hedge_premium')), 2),
    'hedge_lead_weeks', game.param('hedge_lead_weeks'), 'hedges', v_hedges, 'usd', v_usd,
    'plans', v_plans, 'styles', v_styles);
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
          'flights', sum(flights), 'cancelled', sum(cancelled), 'groundings', sum(groundings),
          'currency_effect_inr', round(sum(fx_effect_inr)), 'fuel_hedge_saved_inr', round(sum(hedge_inr)))
        from public.airline_daily where airline_id = v_a and game_day > v_d - 28),
      'cost_per_seat_km_vs_industry', (select jsonb_object_agg(b.line, jsonb_build_object('industry_median', round(b.median_inr_ask, 3)))
        from public.cost_benchmarks b where b.world_id = w.id and b.week = (select max(week) from public.cost_benchmarks where world_id = w.id)),
      'ask_last_28_days', (select sum(ask) from public.airline_daily where airline_id = v_a and game_day > v_d - 28),
      'quarters', (select jsonb_agg(jsonb_build_object('quarter', q.quarter, 'revenue', round(q.revenue), 'operating_profit', round(q.op_profit),
                                                       'tax', round(q.tax_inr), 'load_factor', q.load_factor, 'rank', q.rank) order by q.quarter desc)
        from (select * from public.quarterly_reports where airline_id = v_a order by quarter desc limit 4) q),
      'strategies', (select jsonb_build_object('fuel_hedge', o.hedge_share, 'dollar_hedge', o.usd_hedge_share,
                                               'maintenance', o.maint_plan, 'operating_style', o.op_style)
        from public.airline_ops o where o.airline_id = v_a),
      'fleet', (select jsonb_object_agg(s, n) from (select status s, count(*) n from public.aircraft where airline_id = v_a group by 1) x),
      'shocks_now', (select jsonb_agg(jsonb_build_object('kind', e.kind, 'until_week', game.week_of(e.ends_day), 'details', e.payload))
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
        'seats_28d', d.seats, 'passengers_28d', d.pax, 'load_factor_28d', round(d.pax / nullif(d.seats, 0), 3),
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
                                        'denied_boarding', denied, 'way_of_selling', strategy) order by week)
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
