// Revenue management, the second engine (migration 0052, spec 14.40): inventory control with a bid price, Saver and
// Flexi, overbooking, 52 weeks on sale, booking curves, levers for every flight week, the week sheet and the preview.
export async function checks38(t) {
  const { q, one, ok, as, fails, w11Params } = t;
  await as(null);
  console.log('Revenue management, the second engine (0052)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000038a1', P2 = '00000000-0000-0000-0000-0000000038b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm)
    values ('Test 38', 0.5, 25, false, 0, true, 'v2') returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3800' from w returning world_id`);
  await as(P1);
  const A = await one(`select public.found_airline('test3800', 'Bid Air', 'BD', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test3800', 'Other Air', 'OT', 'DEL')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const run = async (n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  await as(P1);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const plane = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, plane, R]);
  await as(null);
  while (await day() < 15) await run(1);   // three weeks of selling

  // ---------- the engine ----------
  const weeks = await q(`select week, seats_e::float se, price_e::float pe, price_f::float pf, saver_open so, bid_e::float bid,
      (bk_be + bk_l + bk_u)::float sold, coalesce(bk_f, 0)::float flexi, ob_e::float ob, exp_e::float exp, spill::float spill,
      sold_n, price_n, bid_n from public.route_weeks where route_id = $1 order by week`, [R]);
  const w0 = weeks[0].week, last = weeks[weeks.length - 1].week, now = Number(await one(`select game.week_of($1)`, [await day()]));
  ok('a year on sale: flight weeks from this one to 51 weeks ahead', last - now === 51 && weeks.length >= 50, `${w0}..${last}, now ${now}`);
  ok('every flight week has its own fares, bid price and Saver state', weeks.every((w) => w.pe > 0 && w.pf > w.pe && w.bid !== null && w.so !== null));
  ok('fares differ by flight week (not one price for all)', new Set(weeks.map((w) => w.pe)).size > 3, `${new Set(weeks.map((w) => w.pe)).size} Saver fares`);
  const near = weeks.find((w) => w.week === now + 1), far = weeks.find((w) => w.week === now + 3);
  ok('Saver is closed for next week\'s flights (within 7 days of departure) and open three weeks out', near && near.so === false && far && far.so === true);
  ok('Flexi sells beside Saver, a minority of economy', weeks.reduce((s, w) => s + w.flexi, 0) > 0
    && weeks.reduce((s, w) => s + w.flexi, 0) < 0.6 * weeks.reduce((s, w) => s + w.sold, 0),
    `${weeks.reduce((s, w) => s + w.flexi, 0).toFixed(1)} of ${weeks.reduce((s, w) => s + w.sold, 0).toFixed(1)}`);
  ok('overbooking (Standard): more economy seats on sale than in the cabin, never sold beyond them',
    weeks.every((w) => w.ob > 0 && w.sold <= w.se + w.ob + 0.01), `${weeks[0].ob} extra seats`);
  ok('each flight week expects its sales by departure, at least what it has sold', weeks.every((w) => w.exp >= w.sold - 0.1));
  const curve = weeks.find((w) => w.week === now + 1);
  ok('the booking curve: seats sold, fare and bid price recorded for each week before the flight week',
    curve.sold_n.length === 52 && curve.sold_n[1] !== null && curve.sold_n[2] !== null && curve.price_n[1] > 0 && curve.sold_n[1] >= curve.sold_n[2],
    JSON.stringify(curve.sold_n.slice(0, 4)));

  // ---------- the levers ----------
  await as(P1);
  await q(`select public.set_rm_network($1, 'top', 'off', 14)`, [A]);
  ok('the network\'s levers: policy on every open route, overbooking and Saver closing kept',
    (await one(`select strategy from public.route_plans where route_id = $1`, [R])) === 'top'
    && (await one(`select overbook || ':' || saver_days from public.airline_rm where airline_id = $1`, [A])) === 'off:14');
  // 0067: a route's own overbooking and a flight week's own levers have no player function any more. The engine still
  // reads them (the computer-run airlines' routes sell their own way), so the checks below write the rows themselves.
  await q(`update public.route_plans set overbook = 'aggressive' where route_id = $1`, [R]);
  const wk = now + 4, hi = ref * 2;
  await q(`insert into public.route_week_plans (route_id, week, policy, fare_min, set_day) values ($1, $2, 'fill', $3, 0)`, [R, wk, hi]);
  await fails('only Saver closing days of 3, 7, 14 or 21 (or, from 0058, to the last day)', `select public.set_rm_network('${A}', null, null, 5)`, /Saver can (close|stay on sale)/);
  await as(P2);
  await fails('a player sets only their own airline\'s levers', `select public.set_rm_network('${A}', 'fill')`, /Not your|not your/i);
  await as(null);
  ok('the lever tables are private to their airline (row-level security)', Number(await one(`select count(*) from pg_policies
    where tablename in ('airline_rm', 'route_week_plans') and qual like '%auth.uid()%'`)) >= 2);

  // ---------- the preview ----------
  await as(P1);
  const before = await one(`select md5(string_agg(route_id || ':' || week || ':' || bk_l || ':' || coalesce(price_e, 0), ',' order by route_id, week)) from public.route_weeks where world_id = $1`, [W]);
  const t0 = Date.now();
  const pv = await one(`select public.rm_preview($1, $2, null, $3)`, [A, R,
    JSON.stringify([{}, { overbook: 'off' }, { overbook: 'aggressive' }])]);
  const ms = Date.now() - t0;
  const after = await one(`select md5(string_agg(route_id || ':' || week || ':' || bk_l || ':' || coalesce(price_e, 0), ',' order by route_id, week)) from public.route_weeks where world_id = $1`, [W]);
  const [cur, off, agg] = pv.options;
  ok('the preview sells the next 8 flight weeks forward under each choice, and changes nothing', pv.options.length === 3 && before === after
    && pv.weeks[1] - pv.weeks[0] === 7 && cur.revenue > 0 && cur.seats > 0, `${ms} ms, ${JSON.stringify(cur)}`);
  ok('overbooking off from now: no more bumped than now; aggressive: more sold, fewer seats flown empty, at least as many bumped',
    off.bumped <= cur.bumped + 0.01 && agg.bumped >= off.bumped - 0.01 && agg.sold > off.sold && agg.spoil < off.spoil,
    `off ${off.sold}/${off.spoil}/${off.bumped}, aggressive ${agg.sold}/${agg.spoil}/${agg.bumped} (${agg.compensation})`);
  const dm = await one(`select public.rm_preview($1, $2, $3, $4)`, [A, R, now + 6, JSON.stringify([{ demand_pct: -50 }, { demand_pct: 100 }])]);
  ok('expecting more demand prices a flight week higher', dm.options[1].avg_fare > dm.options[0].avg_fare,
    `${dm.options[0].avg_fare} against ${dm.options[1].avg_fare}`);
  const pol = await one(`select public.rm_preview($1, $2, $3, $4)`, [A, R, now + 6, JSON.stringify([{ policy: 'fill' }, { policy: 'top' }])]);
  ok('Fill every seat sells more seats at a lower fare than Top fares', pol.options[0].sold >= pol.options[1].sold
    && pol.options[0].avg_fare <= pol.options[1].avg_fare, JSON.stringify(pol.options.map((o) => [o.sold, o.avg_fare, o.revenue])));
  await fails('one to five choices', `select public.rm_preview('${A}', '${R}', null, '[]')`, /one to five/);

  // ---------- the week's levers in force at the next selling ----------
  await as(null);
  await run(7);
  const fw = (await q(`select price_e::float pe, price_f::float pf, strategy from public.route_weeks where route_id = $1 and week = $2`, [R, wk]))[0];
  ok('a flight week\'s fare floor holds at the next selling, with its own policy', fw.pe >= hi - 5 && fw.strategy === 'fill', JSON.stringify(fw));
  const ob = await q(`select ob_e::float ob, seats_e::float se from public.route_weeks where route_id = $1 and week = $2`, [R, wk + 2]);
  ok('the route\'s aggressive overbooking: more seats on sale than Standard', ob[0].ob > weeks[0].ob, `${ob[0].ob} against ${weeks[0].ob}`);

  // ---------- after the flight ----------
  while (await day() < 29) await run(1);
  const flown = await q(`select seats_e::float + seats_b::float seats, flown_e::float + flown_b::float flown, spoil::float spoil, comp::float comp
    from public.route_weeks where route_id = $1 and flown_e is not null order by week`, [R]);
  ok('each flown week records the seats flown empty (spoil)', flown.length >= 2 && flown.every((f) => Math.abs(f.spoil - Math.max(0, f.seats - f.flown)) < 0.01),
    flown.map((f) => `${f.flown.toFixed(0)}/${f.seats} spoil ${f.spoil.toFixed(1)}`).join(', '));

  await q(`update public.game_params set num = 26 where key = 'sale_weeks'`);
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
