// The CEO's chair, the picture and the call (migration 0061, spec 14.49): the flight weeks on a calendar, the chosen weeks'
// bookings, the forecast moved by hand on several weeks at once, and the money both ways before it is set. The world has
// no swing, no hidden demand and no events.
export async function checks47(t) {
  const { q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('The CEO\'s chair: flight weeks, the picture and the forecast call (0061)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000047a1', P2 = '00000000-0000-0000-0000-0000000047b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = '00000000-0000-0000-0000-0000000047f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 47', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4700')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4700', 'Call Air', 'CL', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4700', 'Other Air', 'OT', 'BOM')`);
  await as(null);
  const ref = async (a, b) => Number(await one(`select round(ref_fare)::int from public.markets where a = $1 and b = $2`, [a, b]));
  const fare = await ref('BOM', 'DEL');
  const acOf = async (al) => await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [al]);
  const acA = await acOf(A), acB = await acOf(B);
  await as(P1);
  const RA = await one(`select public.open_route($1, 'BOM', 'DEL', ${fare})`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 14)`, [A, acA, RA]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const RB = await one(`select public.open_route($1, 'BOM', 'DEL', ${fare})`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 14)`, [B, acB, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };
  await run(70);   // ten weeks
  const last = Math.floor((await day() + 6) / 7), v0 = last + 1;

  // ---- the flight weeks on sale ----
  await as(P1);
  const cw = await one(`select public.chair_weeks($1, $2)`, [A, RA]);
  await as(null);
  const on = await q(`select week, (seats_e + seats_b)::float8 as seats, (bk_be + bk_l + bk_u + bk_b)::float8 as sold from public.route_weeks
    where route_id = $1 and flown_e is null and week > $2 and seats_e > 0 order by week`, [RA, last]);
  ok('the calendar lists every flight week on sale with its seats and bookings',
    cw.week_now === last && cw.weeks.length === on.length && cw.weeks.length > 40 && cw.weeks[0].week === v0 && cw.weeks[0].n === 1
      && cw.weeks.every((w, i) => w.week === on[i].week && Math.abs(w.seats - on[i].seats) <= 0.5 && Math.abs(w.sold - on[i].sold) <= 0.5) && cw.pricing === 'autopilot',
    `${cw.weeks.length} weeks from ${cw.weeks[0].week}`);
  await as(P1);
  const al = await one(`select public.rm_alerts($1, $2)`, [A, RA]);
  await as(null);
  const kinds = Object.fromEntries(al.map((x) => [x.week, x.kind]));
  ok('a week worth a look is one the older flight-weeks list flags, for the same reason',
    cw.weeks.every((w) => (w.kind ?? null) === (kinds[w.week] ?? null)), `${al.length} flagged: ${JSON.stringify(al.slice(0, 3).map((x) => [x.week, x.kind]))}`);
  const us = await q(`select h.week - h.sell_week as n, avg((h.t_be + h.t_l + h.t_u + h.t_b) / nullif(h.seats_e + h.seats_b, 0))::float8 as share
    from public.route_week_history h where h.route_id = $1 and h.week - h.sell_week >= 0
     and h.week in (select x.week from public.route_weeks x where x.route_id = $1 and x.flown_e is not null order by x.week desc limit 13) group by 1 order by 1`, [RA]);
  ok('the usual share sold by weeks before departure comes from the route\'s flown weeks',
    cw.usual.length === us.length && us.length > 0 && cw.usual.every((u, i) => u.n === us[i].n && Math.abs(u.share - us[i].share) < 1e-4)
      && cw.weeks.filter((w) => w.usual != null).length > 0, `${us.length} points; at departure ${cw.usual[0].share}`);

  // ---- the picture ----
  const W1 = v0 + 3, W2 = v0 + 4, W3 = v0 + 6;
  await as(P1);
  const pic = await one(`select public.chair_picture($1, $2, $3::int[])`, [A, RA, [W1]]);
  const pic2 = await one(`select public.chair_picture($1, $2, $3::int[])`, [A, RA, [W1, W3]]);
  await as(null);
  const now1 = cw.weeks.find((w) => w.week === W1);
  const tail = pic[pic.length - 1];
  ok('the picture of one flight week is its bookings by weeks before it flies, ending where it stands now',
    pic.length >= 2 && tail.n === W1 - last && Math.abs(tail.share - now1.sold / now1.seats) < 2e-3 && pic.every((p, i) => i === 0 || p.n === pic[i - 1].n - 1),
    `${pic.length} points, now ${tail.share} at ${tail.n} weeks out, fare ${tail.fare}`);
  ok('several weeks are drawn over the stretch every one of them has been on sale', pic2.length >= 1 && pic2[pic2.length - 1].n === W3 - last
    && pic2.length <= pic.length, `${pic2.length} points, the last at ${pic2[pic2.length - 1].n} weeks out`);

  // ---- the money both ways ----
  const hash = async () => await one(`select md5(string_agg(md5(x::text), '' order by x.route_id, x.week)) from public.route_weeks x join public.routes r on r.id = x.route_id where r.world_id = $1`, [W]);
  const h0 = await hash();
  await as(P1);
  const lq = await one(`select public.lever_quote($1, $2, $3::int[], 30)`, [A, RA, [W1]]);
  const pv = await one(`select public.rm_preview($1, $2, $3, '[{}, {"demand_pct": 30}]'::jsonb)`, [A, RA, W1]);
  await as(null);
  ok('with the travellers as autopilot expects, the quote is the engine sold forward: the same money as the older preview',
    Number(lq.as_expected.hold) === Number(pv.options[0].net) && Number(lq.as_expected.set) === Number(pv.options[1].net) && Number(lq.as_expected.hold) > 0,
    `hold ${lq.as_expected.hold} / ${pv.options[0].net}, moved ${lq.as_expected.set} / ${pv.options[1].net}`);
  ok('if the travellers come as the moved forecast says, the flight week earns more than when they come as expected',
    Number(lq.as_set.hold) > Number(lq.as_expected.hold) && Number(lq.as_set.set) > Number(lq.as_expected.set) && lq.pct === 30
      && Number(lq.ask) > 0 && Number(lq.seats) === Math.round(now1.seats),
    `as it says: hold ${lq.as_set.hold}, moved ${lq.as_set.set}; as expected: hold ${lq.as_expected.hold}, moved ${lq.as_expected.set}; seats ${lq.seats}`);
  ok('the quote changes nothing: every flight week is as it was, and no forecast is set', await hash() === h0
    && Number(await one(`select count(*) from public.route_week_plans wp join public.routes r on r.id = wp.route_id where r.world_id = $1`, [W])) === 0);
  await as(P1);
  const lqa = await one(`select public.lever_quote($1, $2, $3::int[], 30)`, [A, RA, [W2]]);
  const lqb = await one(`select public.lever_quote($1, $2, $3::int[], 30)`, [A, RA, [W1, W2]]);
  const lqn = await one(`select public.lever_quote($1, $2, $3::int[], -20)`, [A, RA, [W1]]);
  await as(null);
  const add = (k, j) => Number(lq[k][j]) + Number(lqa[k][j]);
  ok('several flight weeks at once: the sum of each week\'s own quote',
    ['as_expected', 'as_set'].every((k) => ['hold', 'set'].every((j) => Math.abs(add(k, j) - Number(lqb[k][j])) <= 4))
      && JSON.stringify(lqb.weeks) === JSON.stringify([W1, W2]) && Number(lqb.seats) === Number(lq.seats) + Number(lqa.seats),
    `two weeks: ${JSON.stringify(lqb.as_set)} against ${add('as_set', 'hold')}, ${add('as_set', 'set')}`);
  ok('a forecast moved down: fewer travellers earn less, whichever way it is set',
    Number(lqn.as_set.hold) < Number(lqn.as_expected.hold) && Number(lqn.as_expected.hold) === Number(lq.as_expected.hold),
    `as it says: hold ${lqn.as_set.hold}, moved ${lqn.as_set.set}; as expected: hold ${lqn.as_expected.hold}, moved ${lqn.as_expected.set}`);

  // ---- setting it ----
  await as(P1);
  const n = Number(await one(`select public.set_forecast($1, $2, $3::int[], 30)`, [A, RA, [W1, W3]]));
  const cw2 = await one(`select public.chair_weeks($1, $2)`, [A, RA]);
  const lqh = await one(`select public.lever_quote($1, $2, $3::int[], 50)`, [A, RA, [W1]]);
  await as(null);
  const plans = await q(`select week, demand_pct from public.route_week_plans where route_id = $1 order by week`, [RA]);
  ok('the forecast is set for the chosen weeks only, and the calendar shows them as set by hand',
    n === 2 && plans.length === 2 && plans[0].week === W1 && plans[1].week === W3 && plans.every((p) => p.demand_pct === 30)
      && cw2.weeks.filter((w) => w.pct != null).map((w) => w.week).join() === [W1, W3].join() && cw2.weeks.find((w) => w.week === W1).pct === 30,
    JSON.stringify(plans));
  ok('once set, "left alone" in a new quote means the forecast as it now stands',
    Number(lqh.as_expected.hold) === Number(lq.as_expected.set), `${lqh.as_expected.hold} against ${lq.as_expected.set}`);
  await as(P1);
  await q(`select public.set_forecast($1, $2, $3::int[], 0)`, [A, RA, [W1, W3]]);
  await as(null);
  ok('zero puts the weeks back on autopilot', Number(await one(`select count(*) from public.route_week_plans where route_id = $1`, [RA])) === 0);

  // ---- who and what is refused ----
  await as(P1);
  await t.fails('a forecast not moved is not a quote', `select public.lever_quote('${A}', '${RA}', array[${W1}], 0)`, /can move from/);
  await t.fails('nor one moved beyond +100%', `select public.lever_quote('${A}', '${RA}', array[${W1}], 150)`, /can move from/);
  await t.fails('more than twelve weeks at once', `select public.lever_quote('${A}', '${RA}', array(select generate_series(${v0}, ${v0 + 12})), 20)`, /one to twelve/);
  await t.fails('a week that is no longer on sale', `select public.lever_quote('${A}', '${RA}', array[${last}], 20)`, /not on sale/);
  await t.fails('a route that is not the airline\'s own', `select public.lever_quote('${A}', '${RB}', array[${W1}], 20)`, /not open/);
  await t.fails('setting beyond the range', `select public.set_forecast('${A}', '${RA}', array[${W1}], -60)`, /can move from/);
  await as(P2);
  await t.fails('another airline\'s quote', `select public.lever_quote('${A}', '${RA}', array[${W1}], 20)`, /./);
  await t.fails('another airline\'s forecast', `select public.set_forecast('${A}', '${RA}', array[${W1}], 20)`, /./);
  await t.fails('another airline\'s calendar', `select public.chair_weeks('${A}', '${RA}')`, /Not your airline/);
  await t.fails('another airline\'s picture', `select public.chair_picture('${A}', '${RA}', array[${W1}])`, /Not your airline/);
  await as(null);
  await q(`update public.airlines set user_id = null, is_ai = true where id = $1`, [B]);
  await as(P1);
  await t.fails('a computer-run airline\'s calendar is refused to a player', `select public.chair_weeks('${B}', '${RB}')`, /Not your airline/);
  await t.fails('and its picture', `select public.chair_picture('${B}', '${RB}', array[${W1}])`, /Not your airline/);
  await as(null);
  await q(`update public.airlines set user_id = $2, is_ai = false where id = $1`, [B, P2]);
  await as(P2);
  await q(`select public.set_pricing($1, 'list')`, [B]);
  await t.fails('on the price list there is no forecast to move', `select public.lever_quote('${B}', '${RB}', array[${W1}], 20)`, /price list/);
  await t.fails('nor to set', `select public.set_forecast('${B}', '${RB}', array[${W1}], 20)`, /price list/);
  const cwb = await one(`select public.chair_weeks($1, $2)`, [B, RB]);
  ok('and the calendar says so', cwb.pricing === 'list', cwb.pricing);
  await q(`select public.close_route($1, $2)`, [B, RB]);
  const cwc = await one(`select public.chair_weeks($1, $2)`, [B, RB]);
  ok('a closed route has no flight week to decide on', cwc.weeks.length === 0, `${cwc.weeks.length}`);
  await as(null);
  const vol = await q(`select p.proname, p.provolatile from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('chair_weeks', 'chair_picture') order by 1`);
  ok('the calendar and the picture only read', vol.length === 2 && vol.every((v) => v.provolatile === 's'), JSON.stringify(vol));
}
