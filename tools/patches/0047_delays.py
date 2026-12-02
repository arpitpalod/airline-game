# Migration 0047: brand recovery, delay costs by region, missed connections. Built with tools/fnpatch.py.
HEAD = r"""-- Migration 0047: brand that falls fast and rebuilds slowly, delay costs by region, missed connections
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
"""

DLY = """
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

"""

PATCHES = [
    ('game.day_results', [
        ("""  v_pbh numeric; v_res numeric := game.param('pilot_reserve'); v_aug_bh numeric := game.param('pilot_aug_bh'); v_aug numeric := game.param('pilot_aug_mult');
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._gd;
  -- Step 6: results""",
         """  v_pbh numeric; v_res numeric := game.param('pilot_reserve'); v_aug_bh numeric := game.param('pilot_aug_bh'); v_aug numeric := game.param('pilot_aug_mult');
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
  -- Step 6: results"""),
        ("""  insert into public.route_daily (route_id, game_day, airline_id, flights, seats_econ, seats_biz, pax_econ, pax_biz,
                                  spill, revenue_inr, var_cost_inr, aircraft_cost_inr)
  select p.route_id, p_day, p.airline_id, 2 * p.f, round(2 * p.cap_e), round(2 * p.cap_b), p.pe, p.pb, round(2 * p.spill),
         round(p.rev + p.anc),
         round(c.var + g.dist_rev_share * p.rev + g.service_inr_pax * (p.pe + p.pb) + p.anc_cost + p.sales_x),
         round(c.acx)""",
         DLY + """  insert into public.route_daily (route_id, game_day, airline_id, flights, seats_econ, seats_biz, pax_econ, pax_biz,
                                  spill, revenue_inr, var_cost_inr, aircraft_cost_inr, delay_inr, late_flights, long_delays, missed_cx)
  select p.route_id, p_day, p.airline_id, 2 * p.f, round(2 * p.cap_e), round(2 * p.cap_b), p.pe, p.pb, round(2 * p.spill),
         round(p.rev + p.anc),
         round(c.var + g.dist_rev_share * p.rev + g.service_inr_pax * (p.pe + p.pb) + p.anc_cost + p.sales_x
               + coalesce(dl.care + dl.comp + dl.refund + dl.crew, 0)),   -- 0047: delays and missed connections
         round(c.acx),
         round(coalesce(dl.care + dl.comp + dl.refund + dl.crew, 0)), round(coalesce(dl.late, 0), 2),
         round(coalesce(dl.long_, 0), 3), round(coalesce(dl.missed, 0), 1)"""),
        ("""           where x.flown group by x.route_id) c on c.route_id = p.route_id;""",
         """           where x.flown group by x.route_id) c on c.route_id = p.route_id
    left join pg_temp._dly dl on dl.route_id = p.route_id;"""),
        ("""  update public.airline_finance fin set cash_inr = fin.cash_inr - c.comp from pg_temp._comp c where c.airline_id = fin.airline_id;""",
         """  update public.airline_finance fin set cash_inr = fin.cash_inr - c.comp from pg_temp._comp c where c.airline_id = fin.airline_id;
  -- 0047: delays and missed connections, a cost in the day's results (Other) and out of cash now
  insert into public.transactions (airline_id, game_day, kind, amount_inr, note, pnl_inr)
  select airline_id, p_day, 'delays', -round(sum(care + comp + refund + crew)), 'Delays and missed connections', -round(sum(care + comp + refund + crew))
    from pg_temp._dly group by airline_id having round(sum(care + comp + refund + crew)) >= 1;
  update public.airline_finance fin set cash_inr = fin.cash_inr - d.cost
    from (select airline_id, round(sum(care + comp + refund + crew)) as cost from pg_temp._dly group by airline_id
          having round(sum(care + comp + refund + crew)) >= 1) d
   where d.airline_id = fin.airline_id;"""),
        ("""    fuel_kg, hedge_inr, groundings, usd_cost_usd, usd_cost_inr, usd_hedge_inr, fx_effect_inr, c_insurance, i_cash, c_comp)""",
         """    fuel_kg, hedge_inr, groundings, usd_cost_usd, usd_cost_inr, usd_hedge_inr, fx_effect_inr, c_insurance, i_cash, c_comp,
    c_delay, late_flights, long_delays, missed_cx)"""),
        ("""         round(coalesce(fl.ins, 0)), round(greatest(0, fin.cash_inr) * g.cash_interest_year / 364), coalesce(cp.comp, 0)""",
         """         round(coalesce(fl.ins, 0)), round(greatest(0, fin.cash_inr) * g.cash_interest_year / 364), coalesce(cp.comp, 0),
         coalesce(dy.cost, 0), round(coalesce(dy.late, 0), 2), round(coalesce(dy.long_, 0), 3), round(coalesce(dy.missed, 0), 1)"""),
        ("""    left join pg_temp._cut cu on cu.airline_id = al.id
   where al.world_id = p_world and al.status = 'active' and al.first_flight_day <= p_day;""",
         """    left join pg_temp._cut cu on cu.airline_id = al.id
    left join (select airline_id, round(sum(care + comp + refund + crew)) as cost, sum(late) as late, sum(long_) as long_, sum(missed) as missed
                 from pg_temp._dly group by airline_id) dy on dy.airline_id = al.id   -- 0047
   where al.world_id = p_world and al.status = 'active' and al.first_flight_day <= p_day;"""),
        ("""     set brand = round(least(100, greatest(0, al.brand + g.brand_drift * (
""",
         """     set brand_day = (   -- 0047: today's target; brand moves toward its smoothed value below, faster down than up
"""),
        ("""              + g.brand_mkt_max * (1 - exp(-al.marketing_inr_day / (g.brand_mkt_inr_pax * greatest(d.pax, g.brand_mkt_min_pax))))
           - al.brand))), 2)
""",
         """              + g.brand_mkt_max * (1 - exp(-al.marketing_inr_day / (g.brand_mkt_inr_pax * greatest(d.pax, g.brand_mkt_min_pax))))
              - v_long_k * coalesce(d.long_delays / nullif(d.flights, 0), 0)   -- 0047: flights more than 3 hours late
              - v_miss_k * coalesce(d.missed_cx / nullif(d.pax, 0), 0))        -- 0047: passengers who missed a connection
"""),
        ("""   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';""",
         """   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';
  update public.airlines al
     set brand_target = coalesce(al.brand_target, al.brand_day) + v_tsm * (al.brand_day - coalesce(al.brand_target, al.brand_day))
    from public.airline_daily d
   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';
  update public.airlines al
     set brand = round(least(100, greatest(0, al.brand
                   + case when al.brand_target < al.brand then v_down else v_up end * (al.brand_target - al.brand))), 2)
    from public.airline_daily d
   where d.airline_id = al.id and d.game_day = p_day and al.world_id = p_world and al.status = 'active';"""),
    ]),
    ('game.sell_book', [
        ("""  with t as (
    select d.r1 as route_id, d.week, d.dbe * d.fe as cbe, d.dl * d.fe as cl, d.du * d.fe as cu, d.dbb * d.fb as cb, d.pe1 as pe, d.pb1 as pb from pg_temp._cd d
    union all
    select d.r2, d.week, d.dbe * d.fe, d.dl * d.fe, d.du * d.fe, d.dbb * d.fb, d.pe2, d.pb2 from pg_temp._cd d
    union all
    select r.r1, r.week, r.rbe * r.fr, r.rl * r.fr, r.ru * r.fr, 0, d.pe1, null from pg_temp._rc r join pg_temp._cd d on d.r1 = r.r1 and d.r2 = r.r2 and d.week = r.week
    union all
    select r.r2, r.week, r.rbe * r.fr, r.rl * r.fr, r.ru * r.fr, 0, d.pe2, null from pg_temp._rc r join pg_temp._cd d on d.r1 = r.r1 and d.r2 = r.r2 and d.week = r.week)
  select route_id, week, sum(cbe) as cbe, sum(cl) as cl, sum(cu) as cu, sum(cb) as cb,
         sum((cbe + cl + cu) * pe) as rev_e, sum(cb * coalesce(pb, 0)) as rev_b
    from t group by route_id, week;""",
         """  with t as (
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
   group by t.route_id, t.week;"""),
        ("""         rev_cx = x.rev_cx + coalesce(c.rev_e + c.rev_b, 0) * z.fxm, disp = x.disp + z.disp""",
         """         rev_cx = x.rev_cx + coalesce(c.rev_e + c.rev_b, 0) * z.fxm, disp = x.disp + z.disp,
         cx_wh = x.cx_wh + coalesce(c.cwh, 0)   -- 0047"""),
    ]),
    ('public.ops_preview', [
        ("""           'over_list', coalesce(c.over_list, '[]'::jsonb),""",
         """           'over_list', coalesce(c.over_list, '[]'::jsonb),
           -- 0047: delay costs a week at this style's on-time, scaled from the last 4 weeks' (an estimate)
           'delay_week', round(v_dly * game.delay_scale(least(0.99, greatest(0, coalesce(c.otp_sched + cp.otp_delta + s.otp_delta,
                                                                                          ra.otp - cs.otp_delta + s.otp_delta))))
                               / nullif(game.delay_scale(ra.otp), 0)),"""),
        ("""  v_plans jsonb; v_styles jsonb; v_hedges jsonb; v_usd jsonb;
begin""",
         """  v_plans jsonb; v_styles jsonb; v_hedges jsonb; v_usd jsonb;
  v_dly numeric;   -- 0047: delays and missed connections a week, last 4 weeks
begin"""),
        ("""  v_day := greatest(rw.game_day, 1);""",
         """  v_day := greatest(rw.game_day, 1);
  v_dly := (select coalesce(sum(d.c_delay), 0) / 4 from public.airline_daily d where d.airline_id = p_airline and d.game_day > v_day - 28);"""),
    ]),
    ('public.consultant_data', [
        ("""          'interest', round(sum(c_interest)), 'other', round(sum(c_other - c_comp)),""",
         """          'interest', round(sum(c_interest)), 'other', round(sum(c_other - c_comp - c_delay)),
          -- 0047: delays and missed connections (meals, hotels, refunds, compensation, crew overtime)
          'delays_and_missed_connections', round(sum(c_delay)), 'late_flights', round(sum(late_flights)),
          'flights_over_3_hours_late', round(sum(long_delays), 1), 'missed_connections', round(sum(missed_cx)),"""),
        ("""      'brand', round(al.brand, 1), 'on_time', round(al.otp, 3), 'marketing_inr_day', al.marketing_inr_day,""",
         """      'brand', round(al.brand, 1), 'brand_heading_to', round(least(100, greatest(0, al.brand_target)), 1),   -- 0047
      'on_time', round(al.otp, 3), 'marketing_inr_day', al.marketing_inr_day,"""),
    ]),
]
TAIL = ""
