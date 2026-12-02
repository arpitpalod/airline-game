// Delays, missed connections and brand that falls fast and rebuilds slowly (migration 0047, spec 14.38).
export async function checks33(t) {
  const { q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('Delays, missed connections and brand (0047)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult')`);
  const P = async (k) => Number(await one(`select num from public.game_params where key = $1`, [k]));
  const setP = (k, v) => q(`update public.game_params set num = $1 where key = $2`, [v, k]);

  // the region values: every region has every delay rule; worlds made before 0047 have India's
  const keys = ['delay_meal_h_1', 'delay_meal_h_2', 'delay_meal_h_3', 'delay_meal_inr', 'delay_hotel_h', 'delay_hotel_inr', 'delay_refund_h',
    'delay_refund_h_intl', 'delay_comp_h_1', 'delay_comp_h_2', 'delay_comp_h_3', 'delay_comp_1_inr', 'delay_comp_2_inr', 'delay_comp_3_inr',
    'delay_comp_band_1', 'delay_comp_band_2', 'delay_comp_band_3', 'delay_comp_fare_1', 'delay_comp_fare_2', 'delay_comp_fare_3', 'misconn_denied', 'misconn_h'];
  const regs = await q(`select option, vals from public.world_options where setting = 'region' order by sort`);
  ok('all nine regions carry every delay rule', regs.length === 9 && regs.every((r) => keys.every((k) => r.vals[k] !== undefined)),
    regs.map((r) => r.option).join(' '));
  const eu = regs.find((r) => r.option === 'europe').vals, ca = regs.find((r) => r.option === 'canada').vals;
  ok('Europe pays its cancellation bands from 3 hours late; Canada CAD 400, 700, 1,000 at 3, 6 and 9 hours',
    eu.delay_comp_h_1 === 3 && eu.delay_comp_band_1 === 1 && ca.delay_comp_1_inr === 26000 && ca.delay_comp_3_inr === 65000);
  ok('India: no cash for a delay; a missed connection pays the denied-boarding compensation from 3 hours',
    regs[0].option === 'india' && regs[0].vals.delay_comp_h_1 === 99 && regs[0].vals.misconn_denied === 1);
  ok('the chance a late flight is still late at 3 hours, tail 0.9 h', Math.abs(Number(await one(`select game.delay_p(3, 0.9)`)) - Math.exp(-2.75 / 0.9)) < 1e-9);
  ok('the wait for the next flight: 70 a week 1.8 h, 7 a week 24 h, 3.5 a week 48 h',
    Math.abs(Number(await one(`select game.conn_wait_h(70)`)) - 1.8) < 1e-9 && Number(await one(`select game.conn_wait_h(7)`)) === 24
    && Number(await one(`select game.conn_wait_h(3.5)`)) === 48);

  // a hub airline: one aircraft flies Mumbai-Delhi and Mumbai-Goa, both sold network-based, so Delhi-Goa travellers connect
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling)
    values ('Test 33', 0.5, 25, false, 13, true) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3300' from w returning world_id`);
  const wp = (k, v) => q(`insert into public.world_params (world_id, key, num, public) values ($1, $2, $3, true)
    on conflict (world_id, key) do update set num = excluded.num`, [W, k, v]);
  for (const k of keys) await wp(k, regs[0].vals[k]);   // India's rules
  for (const [k, v] of Object.entries({ cancel_km_1: 250, cancel_km_2: 1080, cancel_comp_1_inr: 5000, cancel_comp_2_inr: 7500, cancel_comp_3_inr: 10000,
    denied_comp_inr: 10000, denied_fare_mult: 0 })) await wp(k, v);
  const A = await one(`select public.found_airline('test3300', 'Late Air', 'LA', 'BOM')`);
  await q(`select public.admin_start_world($1)`, [W]);
  const run = async (n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const plane = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  const open = async (x, y) => {
    const fare = Math.round(Number(await one(`select ref_fare from public.markets where a = least($1, $2) and b = greatest($1, $2)`, [x, y])));
    const r = await one(`select public.open_route($1, $2, $3, ${fare})`, [A, x, y]);
    await q(`select public.set_rotation($1, $2, $3, 7)`, [A, plane, r]);
    await q(`select public.set_network($1, $2, true, null, 0.5)`, [A, r]);
    return r;
  };
  const r1 = await open('BOM', 'DEL'), r2 = await open('BOM', 'GOI');
  // exact numbers: on-time from the base and the strategies only, the tail fixed, one rule at a time
  await setP('otp_util_k', 0); await setP('delay_tail_k', 0); await setP('delay_tail_h', 0.9); await setP('delay_crew_mult', 0);
  await setP('delay_refund_take', 0); await setP('delay_night_share', 0); await setP('conn_buffer_h', 1.25);
  await wp('delay_hotel_inr', 0);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const step = async () => { await run(1); return Number(await one(`select max(game_day) from public.airline_daily where airline_id = $1`, [A])); };
  while (await day() < 100) await run(1);
  const wk = Number(await one(`select game.week_of($1)`, [await day()]));
  const ow = await q(`select bk_cx::float + bk_cxb::float as cx, cx_wh::float as wh from public.route_weeks where route_id = $1 and week = $2`, [r1, wk]);
  ok('each connecting traveller waits 24 hours for the next onward flight at 7 a week (recorded when sold)',
    ow.length === 1 && ow[0].cx > 0 && Math.abs(ow[0].wh / ow[0].cx - 24) < 1e-6, ow.length ? `${ow[0].cx.toFixed(1)} connecting, ${(ow[0].wh / ow[0].cx).toFixed(2)} h` : 'no week');

  const otp = Math.min(0.99, (await P('otp_base')) + Number(await one(`select coalesce(mp.otp_delta, 0) + coalesce(st.otp_delta, 0)
    from public.airline_ops ao left join public.maint_plans mp on mp.key = ao.maint_plan left join public.op_styles st on st.key = ao.op_style
    where ao.airline_id = $1`, [A])));
  const expect = async (r, d, mealInr, compAt) => {   // compAt(waitOrHours) -> cash compensation a passenger
    const rd = (await q(`select pax_econ::float + pax_biz::float as pax, delay_inr::float as cost, missed_cx::float as missed, late_flights::float as late,
      flights::float as fl from public.route_daily where route_id = $1 and game_day = $2`, [r, d]))[0];
    const w = (await q(`select (bk_cx + bk_cxb)::float / nullif(bk_be + bk_l + bk_u + bk_b, 0)::float as share, cx_wh::float / nullif(bk_cx + bk_cxb, 0)::float as wait
      from public.route_weeks where route_id = $1 and week = game.week_of($2)`, [r, d]))[0];
    const pr = (h) => (h >= 99 ? 0 : Math.exp(-Math.max(0, h - 0.25) / 0.9));
    const missed = 0.5 * rd.pax * (w.share || 0) * (1 - otp) * pr(1.25);
    const late = (1 - otp) * rd.pax * (pr(2) * mealInr + compAt(null, pr));
    const cost = late + missed * ((w.wait >= 2 ? mealInr : 0) + compAt(w.wait, pr));
    return { rd, missed, cost, late: rd.fl * (1 - otp) };
  };
  // India: meals from 2 hours, no cash for the delay, the denied-boarding Rs 10,000 for a missed connection 3 hours late
  let d = await step();
  const india = await expect(r1, d, 300, (wait) => (wait == null ? 0 : (wait >= 3 ? 10000 : 0)));
  ok('late flights: flights x (1 - on-time)', Math.abs(india.rd.late - india.late) < 0.01, `${india.rd.late} of ${india.rd.fl}`);
  ok('missed connections: half the connecting travellers x late share x chance past the spare time',
    india.missed > 0.05 && Math.abs(india.rd.missed - india.missed) <= 0.05, `${india.rd.missed} (${india.missed.toFixed(3)})`);
  ok('India: meals for the late, and Rs 10,000 plus a meal for each missed connection', Math.abs(india.rd.cost - india.cost) <= 1,
    `${india.rd.cost} against ${india.cost.toFixed(1)}`);
  const ad = (await q(`select c_delay::float, c_other::float, late_flights::float, missed_cx::float from public.airline_daily where airline_id = $1 and game_day = $2`, [A, d]))[0];
  const rsum = Number(await one(`select sum(delay_inr) from public.route_daily where airline_id = $1 and game_day = $2`, [A, d]));
  const tx = Number(await one(`select coalesce(sum(amount_inr), 0) from public.transactions where airline_id = $1 and game_day = $2 and kind = 'delays'`, [A, d]));
  ok('the airline pays its routes\' delays: one line, out of cash, inside Other', ad.c_delay > 0 && Math.abs(ad.c_delay - rsum) <= 2 && tx === -ad.c_delay && ad.c_other >= ad.c_delay,
    `${ad.c_delay} (routes ${rsum}), transaction ${tx}`);

  // Europe: the cancellation bands from 3 hours late, a missed connection too (it arrives 24 hours late); no meals here
  for (const [k, v] of Object.entries({ delay_meal_inr: 0, delay_comp_h_1: 3, delay_comp_band_1: 1, misconn_denied: 0, cancel_km_1: 1500, cancel_km_2: 3500,
    cancel_comp_1_inr: 25000, cancel_comp_2_inr: 40000, cancel_comp_3_inr: 60000 })) await wp(k, v);
  d = await step();
  const europe = await expect(r1, d, 0, (wait, pr) => (wait == null ? pr(3) * 25000 : (wait >= 3 ? 25000 : 0)));
  ok('Europe: EUR 250 (under 1,500 km) for the 3-hour delays and for each missed connection', Math.abs(europe.rd.cost - europe.cost) <= 1,
    `${europe.rd.cost} against ${europe.cost.toFixed(1)}`);

  // the operating styles' delay cost: the punctual one costs least
  const pv = await one(`select public.ops_preview($1)`, [A]);
  const st = pv.styles.filter((s) => s.delay_week != null);
  const best = st.reduce((a, b) => (b.otp > a.otp ? b : a)), worst = st.reduce((a, b) => (b.otp < a.otp ? b : a));
  ok('Ops: each style shows its delay cost a week, the most punctual the least', st.length === pv.styles.length && best.delay_week < worst.delay_week,
    st.map((s) => `${s.key} ${s.otp} ${s.delay_week}`).join(', '));

  // brand: falls at brand_drift_down, rebuilds at brand_drift_up, toward a target lowered by long delays and missed connections
  const up = await P('brand_drift_up'), down = await P('brand_drift_down');
  const tsm = await P('brand_target_smooth');
  const brandDay = async (b) => {
    await q(`update public.airlines set brand = $2 where id = $1`, [A, b]);
    const d0 = await step();
    const r = (await q(`select brand::float, brand_target::float from public.airlines where id = $1`, [A]))[0];
    return { ...r, d0 };
  };
  const hi = await brandDay(95), lo = await brandDay(5);
  ok('brand falls at 4% of the gap a day', hi.brand_target < 95 && Math.abs(hi.brand - Math.round((95 + down * (hi.brand_target - 95)) * 100) / 100) < 0.006,
    `95 -> ${hi.brand} (target ${hi.brand_target.toFixed(2)})`);
  ok('and rebuilds at 1.5%', lo.brand_target > 5 && Math.abs(lo.brand - Math.round((5 + up * (lo.brand_target - 5)) * 100) / 100) < 0.006,
    `5 -> ${lo.brand} (target ${lo.brand_target.toFixed(2)})`);
  // one bad day: the day's target drops, the smoothed target by a tenth of it
  const t0 = Number(await one(`select brand_target from public.airlines where id = $1`, [A]));
  await q('begin');
  await setP('brand_otp_ref', 1.2);   // a bad day: today's target about 28 points lower
  await brandDay(50);
  const day0 = (await q(`select brand_day::float, brand_target::float from public.airlines where id = $1`, [A]))[0];
  await q('rollback');
  ok('one bad day moves the target a tenth of the way: brand does not ratchet down on noise',
    day0.brand_day < t0 - 1 && Math.abs(day0.brand_target - (t0 + tsm * (day0.brand_day - t0))) < 1e-6,
    `day's target ${day0.brand_day.toFixed(1)}, smoothed ${t0.toFixed(1)} -> ${day0.brand_target.toFixed(1)}`);
  await q('begin');
  await setP('brand_long_k', 0); await setP('brand_miss_k', 0);
  const plain = await brandDay(50);
  await q('rollback');
  const full = await brandDay(50);
  const dd = (await q(`select long_delays::float / nullif(flights, 0)::float as lr, missed_cx::float / nullif(pax, 0)::float as mr
    from public.airline_daily where airline_id = $1 and game_day = $2`, [A, full.d0]))[0];
  ok('long delays and missed connections lower the day\'s target, 300 points a unit each (a tenth of it reaches the smoothed target)',
    Math.abs((plain.brand_target - full.brand_target) - tsm * 300 * (dd.lr + dd.mr)) < 0.01 && dd.mr > 0,
    `${(plain.brand_target - full.brand_target).toFixed(3)} points (${(dd.lr * 100).toFixed(2)}% long, ${(dd.mr * 100).toFixed(3)}% missed)`);

  // delays off: nothing is charged
  await setP('delays_on', 0);
  d = await step();
  ok('delays off: no delay cost', Number(await one(`select c_delay from public.airline_daily where airline_id = $1 and game_day = $2`, [A, d])) === 0);
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await setP('otp_util_k', 0.2);
}
