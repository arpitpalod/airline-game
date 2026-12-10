// Autopilot's learning switched on (migration 0064, spec 14.52): the values it ships with, what a quote sells to (the
// airline's own belief, never the market's figures), and price research that starts by itself on every route for every
// airline. The world is checks_49's: no swing, no hidden demand, no events, a fixed id.
export async function checks50(t) {
  const { db, q, one, ok, as, w11Params, shipped64 } = t;
  await as(null);
  console.log('Autopilot\'s learning switched on (0064)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const near = (a, b, rel = 1e-6) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));

  // ---------- what the migration ships ----------
  ok('the migration switches learning on: autopilot 0.84, computer-run airlines 0.87, each city pair its own price sensitivity, research by itself',
    shipped64.autopilot_skill === 0.84 && shipped64.bot_skill === 0.87 && shipped64.ps_market_sd === 0.5 && shipped64.ptest_auto === 1, JSON.stringify(shipped64));
  const SIZES = { ap_skill_top: 0.93, ap_skill_ref: 0.84, ap_fc_week_sd: 0.4, ap_prior_sd: 0.45, ap_obs_sd: 0.3, ap_ps_weeks: 6, ap_ps_floor: 0.7,
    ap_rival_lag: 1, ps_market_sd: 0.5, bot_skill: 0.87, autopilot_skill: 0.84 };
  const PT = { ptest_pct: 0.08, ptest_weeks: 4, ptest_err: 0.05, ptest_cost_rate: 0.005, ptest_min_flown: 4, bot_ptest_payback: 0, ptest_auto: 1 };
  await setp({ ...SIZES, ...PT });

  // ---------- a world: two players, one with a tight and a thin route, the other on the tight market ----------
  const P1 = '00000000-0000-0000-0000-0000000050a1', P2 = '00000000-0000-0000-0000-0000000050b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = '00000000-0000-0000-0000-0000000050f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 50', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5064')`, [W]);   // (test5000 is checks_5's)
  await as(P1);
  const A = await one(`select public.found_airline('test5064', 'Probe Air', 'PB', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test5064', 'Other Air', 'OT', 'DEL')`);
  await as(null);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const thin = (await q(`select case when m.a = 'BOM' then m.b else m.a end as far, m.a, m.b, round(m.ref_fare)::int as ref
    from public.markets m where 'BOM' in (m.a, m.b) and m.zone = 'india' and m.km between 400 and 1500 and (m.n_biz + m.n_lei + m.n_bud) between 150 and 320
    order by game.market_psx($1, m.a, m.b, 0.5) desc limit 1`, [W]))[0];   // the one whose travellers mind the price most
  await as(P1);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);          // tight: a huge market, one aircraft, a rival
  const RT = await one(`select public.open_route($1, 'BOM', $2, ${thin.ref})`, [A, thin.far]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, RT]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, R2]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };

  // ---------- price research starts by itself ----------
  await run(28);   // four weeks: no route has four flown flight weeks behind it yet
  const early = Number(await one(`select count(*) from public.price_tests where world_id = $1`, [W]));
  await run(70);   // ten weeks
  const tests = await q(`select t.airline_id, t.route_id, t.start_week, t.end_week,
      (select count(*)::int from public.route_week_scores s where s.route_id = t.route_id and s.week < t.start_week) as flown
    from public.price_tests t where t.world_id = $1 order by t.route_id`, [W]);
  const routes = [R, RT, R2].sort();
  ok('no research in a route\'s first four weeks; then autopilot starts it on every route of every airline at once, for four weeks',
    early === 0 && tests.length === 3 && tests.map((x) => x.route_id).join() === routes.join() && new Set(tests.map((x) => x.start_week)).size === 1
    && tests.every((x) => x.end_week === x.start_week + 4 && x.flown >= 4 && x.flown <= 5),
    `${early} in the first four weeks; ${tests.length} started in week ${tests[0]?.start_week}, after ${tests[0]?.flown} flown weeks`);
  const logged = await q(`select distinct action from public.activity_log where tbl = 'public.price_tests' and airline_id = any($1)`, [[A, B]]);
  ok('each start is in the activity log as the engine\'s', logged.length === 1 && logged[0].action === 'public.start_price_test', JSON.stringify(logged));

  const d = await day();
  const count = async (al) => Number(await one(`select count(*) from public.price_tests where airline_id = $1`, [al]));
  await db.exec('begin');
  try {
    await q(`delete from public.price_tests where world_id = $1`, [W]);
    await as(P1);
    await t.fails('a signed-in player cannot start it', `select public.start_price_test('${A}', '${RT}')`, /starts its price research by itself/);
  } finally { await db.exec('rollback'); await as(null); }
  await db.exec('begin');
  try {
    await q(`delete from public.price_tests where world_id = $1`, [W]);
    await q(`select public.set_pricing($1, 'list')`, [A]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    ok('an airline on the price list gets none; the other airline\'s starts', await count(A) === 0 && await count(B) === 1);
    await q(`select public.set_pricing($1, 'autopilot')`, [A]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    ok('back on autopilot\'s fares, research starts on both its routes, once', await count(A) === 2 && await count(B) === 1);
  } finally { await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await q(`delete from public.price_tests where world_id = $1`, [W]);
    await q(`update public.airlines set is_ai = true, user_id = null where id = $1`, [B]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    ok('a computer-run airline\'s research starts the same way, with no payback rule', await count(B) === 1 && await count(A) === 2);
    await q(`delete from public.price_tests where world_id = $1`, [W]);
    await setp({ autopilot_skill: 1, bot_skill: 1 });
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    ok('with learning switched off there is nothing to research', await count(A) === 0 && await count(B) === 0);
  } finally { await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await q(`delete from public.price_tests where world_id = $1`, [W]);
    await setp({ ptest_auto: 0 });
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    const none = await count(A) + await count(B);
    await as(P1);
    await q(`select public.start_price_test($1, $2)`, [A, RT]);
    await as(null);
    ok('with ptest_auto 0 it is 0063 again: nothing starts by itself, and a player starts the own', none === 0 && await count(A) === 1);
  } finally { await db.exec('rollback'); await as(null); }

  // ---------- what a quote sells to ----------
  const last = Math.floor((d + 6) / 7), nxt = last + 1;
  const W0 = nxt + 2, W1 = nxt + 9;
  const setup = async () => {
    await q(`select game.sell_g($1)`, [W]);
    await q(`select game.rm_cap($1, $2, $3, $4)`, [W, W0, W1, ['BOM-DEL', `${thin.a}-${thin.b}`]]);
    await q(`select game.rm_setup($1, $2)`, [W, (nxt - 1) * 7 + 1]);
    await q(`delete from pg_temp._r2 where week not between $1 and $2`, [W0, W1]);
    await q(`delete from pg_temp._m2 where week not between $1 and $2`, [W0, W1]);
  };
  const snap = async () => ({
    r: await q(`select airline_id, route_id, a, b, week, fcm::float8, psb::float8, psx::float8, infl::float8 from pg_temp._r2 order by route_id, week`),
    m: await q(`select a, b, week, tb::float8, tl::float8, tu::float8, psx::float8 from pg_temp._m2 order by a, b, week`) });
  await db.exec('begin');
  try {
    await setup();
    const s0 = await snap();
    await q(`select game.rm_believe($1)`, [A]);
    const s1 = await snap();
    const mine0 = s0.r.filter((x) => x.airline_id === A), mine1 = s1.r.filter((x) => x.airline_id === A);
    const rival0 = s0.r.filter((x) => x.airline_id === B), rival1 = s1.r.filter((x) => x.airline_id === B);
    const m0 = (x) => s0.m.find((v) => v.a === x.a && v.b === x.b && v.week === x.week), m1 = (x) => s1.m.find((v) => v.a === x.a && v.b === x.b && v.week === x.week);
    const own0 = (x) => mine0.find((v) => v.a === x.a && v.b === x.b && v.week === x.week);
    ok('autopilot\'s picture differs from the market: its forecast is off and its price figure is not the market\'s',
      mine0.length === 16 && mine0.some((x) => Math.abs(x.fcm - 1) > 0.05) && mine0.some((x) => Math.abs(x.psb / x.psx - 1) > 0.005),
      `forecast ${Math.min(...mine0.map((x) => x.fcm)).toFixed(2)} to ${Math.max(...mine0.map((x) => x.fcm)).toFixed(2)} of the market's; price figure ${Math.min(...mine0.map((x) => x.psb / x.psx)).toFixed(2)} to ${Math.max(...mine0.map((x) => x.psb / x.psx)).toFixed(2)}`);
    ok('a quote\'s travellers are the ones the airline\'s autopilot expects, of every type, and they mind the price as it believes',
      mine0.every((x) => near(m1(x).tb, m0(x).tb * x.fcm, 1e-9) && near(m1(x).tl, m0(x).tl * x.fcm, 1e-9) && near(m1(x).tu, m0(x).tu * x.fcm, 1e-9) && near(m1(x).psx, x.psb, 1e-12))
      && mine1.every((x, i) => near(x.fcm, 1, 1e-12) && near(x.psx, mine0[i].psb, 1e-12) && x.psb === mine0[i].psb && x.infl === mine0[i].infl));
    ok('the rival on the market still forecasts what it forecast and believes what it believed',
      rival0.length === 8 && rival1.every((x, i) => near(x.fcm * m1(x).tb, rival0[i].fcm * m0(x).tb, 1e-9) && x.psb === rival0[i].psb && near(x.psx, own0(x).psb, 1e-12)));
  } finally { await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await setp({ autopilot_skill: 1, bot_skill: 1 });
    await setup();
    const s0 = await snap();
    await q(`select game.rm_believe($1)`, [A]);
    const s1 = await snap();
    ok('with learning switched off a quote is as before: nothing moves', JSON.stringify(s0) === JSON.stringify(s1) && s0.r.every((x) => x.fcm === 1 && x.psb === x.psx));
  } finally { await db.exec('rollback'); }

  // the quote itself, on the thin route (seats to spare: its money follows its travellers), for the flight weeks autopilot
  // expects least of against the market's own figures. Before 0064 the quote sold to the market's travellers, so it moved
  // with them and told the player where the market stood. Now it sells to the travellers autopilot expects.
  const bel = (await q(`select w.week, (game.ap_belief($1, w.week)).fcm::float8 as fcm from generate_series($2::int, $3::int) w(week)`, [RT, nxt + 2, nxt + 13]))
    .sort((x, y) => x.fcm - y.fcm).slice(0, 4);
  const off = bel.reduce((s, x) => s + x.fcm, 0) / bel.length;
  const fix = Math.max(5, Math.min(100, Math.round((1 / off - 1) * 100)));
  const wks = bel.map((x) => x.week).sort((x, y) => x - y);
  const quote = async (pct) => { await as(P1); try { return await one(`select public.lever_quote($1, $2, $3, $4)`, [A, RT, wks, pct]); } finally { await as(null); } };
  const bigger = `update public.markets set n_biz = n_biz * 1.3, n_lei = n_lei * 1.3, n_bud = n_bud * 1.3 where a = '${thin.a}' and b = '${thin.b}'`;
  const t0 = Date.now();
  const qa = await quote(fix);
  const ms = Date.now() - t0;
  let qk, qm, belk;
  await db.exec('begin');
  try {   // the market 30% bigger, autopilot's picture of it unchanged (its forecast level moved down by as much)
    await db.exec(bigger);
    await q(`update game.route_knowledge set prior_err = prior_err - ln(1.3), obs_sum = obs_sum - ln(1.3) * flown where route_id = $1`, [RT]);
    belk = (await q(`select (game.ap_belief($1, $2)).fcm::float8 as fcm`, [RT, wks[0]]))[0].fcm;
    qk = await quote(fix);
  } finally { await db.exec('rollback'); await as(null); }
  await db.exec('begin');
  try {   // the market 30% bigger and autopilot's forecast with it
    await db.exec(bigger);
    qm = await quote(fix);
  } finally { await db.exec('rollback'); await as(null); }
  const bel0 = bel.find((x) => x.week === wks[0]).fcm;
  ok('a quote does not move with the market\'s own travellers: 30% more of them, autopilot\'s picture unchanged, and all four figures are the same',
    near(belk, bel0 / 1.3, 1e-9) && JSON.stringify(qk) === JSON.stringify(qa) && qa.as_expected.hold > 0,
    `weeks ${wks.join(', ')}: autopilot expects ${(100 * off).toFixed(0)}% of the market's travellers; ${JSON.stringify(qa.as_expected)} and ${JSON.stringify(qk.as_expected)} (a quote in ${ms} ms)`);
  ok('it moves with what autopilot expects: 30% more in its forecast, and the weeks are quoted at more money',
    qm.as_expected.hold > qa.as_expected.hold * 1.05, `${qa.as_expected.hold} to ${qm.as_expected.hold}`);
  // (route ids, and with them each flight week's forecast error, differ from run to run: the sizes are for the record)
  ok('and if the travellers come as the moved forecast says, the moved forecast is worth having', qa.as_set.set >= qa.as_set.hold * 0.995,
    `+${fix}%: as expected ${qa.as_expected.hold} to ${qa.as_expected.set}; if they come ${qa.as_set.hold} to ${qa.as_set.set}`);

  // ---------- who may call ----------
  const priv = (await q(`select has_function_privilege('authenticated', 'game.rm_believe(uuid)', 'execute') as believe,
    has_function_privilege('anon', 'public.lever_quote(uuid, uuid, int[], int)', 'execute') as anon,
    has_function_privilege('authenticated', 'public.lever_quote(uuid, uuid, int[], int)', 'execute') as player`))[0];
  ok('the engine\'s new step is not a player\'s to call; the quote is as before', priv.believe === false && priv.anon === false && priv.player === true, JSON.stringify(priv));
}
