// The price test (migration 0063, spec 14.51): what a route shows before one is started, who may start it, the fares it
// sells at while it runs, what autopilot knows afterwards, tests that cannot finish, and the computer-run airlines' own.
// The world has no swing, no hidden demand and no events, and a fixed id (so each market's price sensitivity is the same
// on every run). Autopilot's knowledge is switched on from the first day.
export async function checks49(t) {
  const { db, q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('The price test (0063)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const SIZES = { ap_skill_top: 0.93, ap_skill_ref: 0.84, ap_fc_week_sd: 0.4, ap_prior_sd: 0.45, ap_obs_sd: 0.3, ap_ps_weeks: 6, ap_ps_floor: 0.7,
    ap_rival_lag: 1, ps_market_sd: 0.5, bot_skill: 0.84, autopilot_skill: 0.84 };
  const PT = { ptest_pct: 0.08, ptest_weeks: 4, ptest_err: 0.05, ptest_cost_rate: 0.01, ptest_min_flown: 4, bot_ptest_payback: 8 };
  await setp({ ...SIZES, ...PT });
  const near = (a, b, rel = 1e-6) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));

  // ---------- the piece ----------
  const A0 = '00000000-0000-0000-0000-000000000001';
  const pp = (await q(`select game.pt_psb(0, 0.05, $1, 'BOM', 'DEL', 1.7) as knows, game.pt_psb(1, 0, $1, 'BOM', 'DEL', 1.7) as exact,
      min(game.pt_psb(1, 0.05, $1, 'BOM', lpad(i::text, 3, 'A'), 1) ) as lo, max(game.pt_psb(1, 0.05, $1, 'BOM', lpad(i::text, 3, 'A'), 1)) as hi,
      stddev_pop(ln(game.pt_psb(1, 0.05, $1, 'BOM', lpad(i::text, 3, 'A'), 1))) as sd,
      bool_and(game.pt_psb(1, 0.05, $1, 'BOM', lpad(i::text, 3, 'A'), 1) = game.pt_psb(1, 0.05, $1, 'BOM', lpad(i::text, 3, 'A'), 1)) as fixed
    from generate_series(1, 2000) i`, [A0]))[0];
  ok('a tested city pair is priced with its own figure to within about 10%; the same every time; exactly when autopilot knows everything',
    Number(pp.knows) === 1.7 && Number(pp.exact) === 1.7 && Number(pp.lo) >= Math.exp(-0.1) - 1e-9 && Number(pp.hi) <= Math.exp(0.1) + 1e-9
    && Math.abs(Number(pp.sd) - 0.048) < 0.006 && pp.fixed === true, `${Number(pp.lo).toFixed(3)} to ${Number(pp.hi).toFixed(3)}, sd ${Number(pp.sd).toFixed(3)}`);

  // ---------- a world ----------
  const P1 = '00000000-0000-0000-0000-0000000049a1', P2 = '00000000-0000-0000-0000-0000000049b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = '00000000-0000-0000-0000-0000000049f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 49', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4900')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4900', 'Probe Air', 'PB', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4900', 'Other Air', 'OT', 'DEL')`);
  await as(null);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  // a thin market out of Mumbai whose travellers mind the price much more than the region's (autopilot's guess sits well below)
  const thin = (await q(`select case when m.a = 'BOM' then m.b else m.a end as far, m.a, m.b, round(m.ref_fare)::int as ref, game.market_psx($1, m.a, m.b, 0.5) as psx
    from public.markets m where 'BOM' in (m.a, m.b) and m.zone = 'india' and m.km between 400 and 1500 and (m.n_biz + m.n_lei + m.n_bud) between 150 and 320
      and game.market_psx($1, m.a, m.b, 0.5) > 1.4 order by (m.n_biz + m.n_lei + m.n_bud) limit 1`, [W]))[0];
  await as(P1);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);          // tight: a huge market, one aircraft, a rival
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  const RT = await one(`select public.open_route($1, 'BOM', $2, ${thin.ref})`, [A, thin.far]);   // thin: alone, seats to spare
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
  await run(70);   // ten weeks
  const last = Math.floor((await day() + 6) / 7), nxt = last + 1;

  // ---------- before a test: what the route shows ----------
  await as(P1);
  const st0 = await one(`select public.price_test($1, $2)`, [A, RT]);
  const ch = await one(`select public.chair($1, $2)`, [A, RT]);
  await as(null);
  const bel0 = (await q(`select * from game.ap_belief($1, $2)`, [RT, nxt + 2]))[0];
  ok('autopilot\'s own guess for the thin market is still far from the market\'s figure after ten weeks',
    Number(bel0.psx) > 1.4 && Number(bel0.psb) < Number(bel0.psx) * 0.9, `truth ${Number(bel0.psx).toFixed(2)}, its guess ${Number(bel0.psb).toFixed(2)}`);
  ok('a route with four flown weeks can be tested: it shows the test\'s cost and what the price guesses cost a week, the chair\'s own figure',
    st0.state === 'open' && st0.pct === 8 && st0.weeks === 4 && ch.weeks === 4 && ch.why.price > 0
    && near(st0.cost, 0.01 * ch.score.earned, 0.01) && Math.abs(st0.lost_week - ch.why.price / 4) <= 1 && near(st0.ask_week, ch.score.ask / 4, 1e-4),
    `cost ${st0.cost}, price guesses cost ${st0.lost_week} a week, of ${Math.round(ch.score.earned / 4)} a week earned`);

  // ---------- who may start one ----------
  await as(P2);
  await t.fails('another airline cannot start it', `select public.start_price_test('${A}', '${RT}')`, /not your airline/i);
  await t.fails('nor read it', `select public.price_test('${A}', '${RT}')`, /Not your airline/);
  await as(P1);
  await t.fails('a route that is not the airline\'s own', `select public.start_price_test('${A}', '${R2}')`, /Not your route/);
  await as(null);
  await db.exec('begin');
  try {
    await q(`select public.set_pricing($1, 'list')`, [A]);
    const s = await one(`select public.price_test($1, $2)`, [A, RT]);
    ok('on the price list there is nothing to test', s.state === 'list' && s.cost == null, JSON.stringify(s));
    await t.fails('and none can be started', `select public.start_price_test('${A}', '${RT}')`, /price list/);
  } finally { await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await setp({ autopilot_skill: 1 });
    const s = await one(`select public.price_test($1, $2)`, [A, RT]);
    ok('with autopilot\'s knowledge switched off it knows every market: no test is offered', s.state === 'knows' && s.cost == null, JSON.stringify(s));
    await t.fails('and none can be started', `select public.start_price_test('${A}', '${RT}')`, /already knows/);
  } finally { await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await q(`delete from public.route_week_scores where route_id = $1 and week = (select max(week) from public.route_week_scores where route_id = $1)`, [RT]);
    const s = await one(`select public.price_test($1, $2)`, [A, RT]);
    ok('a route with fewer than four flown weeks is too early', s.state === 'early', JSON.stringify(s));
    await t.fails('and cannot start one', `select public.start_price_test('${A}', '${RT}')`, /for 4 weeks first/);
  } finally { await db.exec('rollback'); }

  // ---------- starting it ----------
  await as(P1);
  const go = await one(`select public.start_price_test($1, $2)`, [A, RT]);
  const st1 = await one(`select public.price_test($1, $2)`, [A, RT]);
  await t.fails('a second test on the same route', `select public.start_price_test('${A}', '${RT}')`, /already running/);
  await as(null);
  const row = (await q(`select * from public.price_tests where route_id = $1`, [RT]))[0];
  ok('it starts with the next week of selling and runs four',
    go.start_week === nxt && go.end_week === nxt + 4 && row.start_week === nxt && row.end_week === nxt + 4 && row.a === thin.a && row.b === thin.b
    && Number(row.cost_est) === Number(st0.cost) && Number(row.lost_week) === Number(st0.lost_week) && st1.state === 'running' && st1.done === 0 && st1.cost == null,
    JSON.stringify(go));
  const logged = await q(`select action, airline_id from public.activity_log where tbl = 'public.price_tests' order by id desc limit 1`);
  ok('the decision is in the activity log', logged.length === 1 && logged[0].airline_id === A && logged[0].action === 'public.start_price_test', JSON.stringify(logged));

  // ---------- one week of selling with the test and without it, each rolled back ----------
  const week = async (pre) => {
    await db.exec('begin');
    try {
      if (pre) await db.exec(pre);
      for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
      return await q(`select h.route_id, h.week, h.week - h.sell_week as n, h.price_s::float8 as ps, h.price_f::float8 as pf, h.price_b::float8 as pb,
          (h.rev_e + h.rev_f + h.rev_b + h.rev_cx)::float8 as rev, (h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as sold
        from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week = $2`, [W, nxt]);
    } finally { await db.exec('rollback'); }
  };
  const key = (x) => x.route_id + ':' + x.week;
  const withT = await week(), without = await week(`delete from public.price_tests`);
  const pair = withT.map((x) => ({ x, y: without.find((v) => key(v) === key(x)) })).filter((p) => p.y);
  const nearRT = pair.filter((p) => p.x.route_id === RT && p.x.n < 16 && p.x.n >= 1 && p.y.ps > 0), farRT = pair.filter((p) => p.x.route_id === RT && p.x.n >= 16);
  const others = pair.filter((p) => p.x.route_id !== RT);
  // the history keeps the fares of the week's last day (day six): dear where six plus the weeks out is even, cheap where odd
  const up = nearRT.filter((p) => (6 + p.x.n) % 2 === 0), down = nearRT.filter((p) => (6 + p.x.n) % 2 === 1);
  const ratio = (l) => l.map((p) => p.x.ps / p.y.ps);
  ok('under the test the near flight weeks sell 8% above autopilot\'s fare one day and 8% below the next',
    up.length >= 6 && down.length >= 6 && ratio(up).every((v) => Math.abs(v - 1.08) < 0.03) && ratio(down).every((v) => Math.abs(v - 0.92) < 0.03),
    `${up.length} dear ${Math.min(...ratio(up)).toFixed(3)} to ${Math.max(...ratio(up)).toFixed(3)}, ${down.length} cheap ${Math.min(...ratio(down)).toFixed(3)} to ${Math.max(...ratio(down)).toFixed(3)}`);
  ok('Flexi keeps its distance above Saver, and the business cabin is left alone',
    nearRT.every((p) => Math.abs((p.x.pf - p.x.ps) - (p.y.pf - p.y.ps)) <= 10 && Math.abs(p.x.pb - p.y.pb) <= 0.02 * p.y.pb), `${nearRT.length} flight weeks`);
  ok('flight weeks 16 weeks out or more, and every other route, sell as without it',
    farRT.length >= 30 && farRT.every((p) => p.x.ps === p.y.ps && p.x.sold === p.y.sold)
    && others.length > 100 && others.every((p) => p.x.ps === p.y.ps && p.x.sold === p.y.sold), `${farRT.length} far flight weeks, ${others.length} on other routes`);
  const sum = (l, f) => l.reduce((s, p) => s + f(p), 0);
  const revT = sum(nearRT, (p) => p.x.rev), rev0 = sum(nearRT, (p) => p.y.rev), revAll = sum(pair.filter((p) => p.x.route_id === RT), (p) => p.y.rev);
  ok('the test costs money while it runs', revT < rev0 && rev0 > 0,
    `the week took ${Math.round(revT)} on the near flight weeks against ${Math.round(rev0)}: ${(100 * (rev0 - revT) / revAll).toFixed(2)}% of the route's ticket money that week`);

  // ---------- four weeks later ----------
  await run((nxt + 3) * 7);   // the test's four weeks of selling: nxt to nxt + 3
  await as(P1);
  const st2 = await one(`select public.price_test($1, $2)`, [A, RT]);
  await as(null);
  const hist = await q(`select h.sell_week, count(*)::int as n from public.route_week_history h
    where h.route_id = $1 and h.sell_week between $2 and $3 group by 1 order by 1`, [RT, nxt, nxt + 3]);
  ok('after its four weeks of selling the test is over', hist.length === 4 && st2.state === 'known' && st2.cost == null, JSON.stringify(st2));
  const bel1 = (await q(`select b.*, game.pt_psb(1, 0.05, $3, $4, $5, b.psx) as want from game.ap_belief($1, $2) b`, [RT, nxt + 8, A, thin.a, thin.b]))[0];
  const belR = (await q(`select * from game.ap_belief($1, $2)`, [R, nxt + 8]))[0];
  ok('autopilot now prices that market with its own figure to within 10%, and its other route as before',
    Number(bel1.psb) === Number(bel1.want) && Math.abs(Math.log(bel1.psb / bel1.psx)) <= 0.1 + 1e-9
    && Math.abs(Math.log(bel1.psb / bel1.psx)) < Math.abs(Math.log(bel0.psb / bel0.psx)) / 3
    && near(belR.psb, await one(`select game.ap_psb(1, 6, 0.7, $1::int, $2::float8)`, [belR.flown, belR.psx]), 1e-9),
    `truth ${Number(bel1.psx).toFixed(3)}: its guess was ${Number(bel0.psb).toFixed(3)}, is ${Number(bel1.psb).toFixed(3)}`);
  await t.fails('a tested market cannot be tested again', `select public.start_price_test('${A}', '${RT}')`, /already knows/);

  // the engine prices with it: with every other error at nothing and the test leaving none, the tested route sells exactly
  // as under an autopilot that knows everything; without the test it does not
  const QUIET = { ap_fc_week_sd: 0, ap_obs_sd: 1e-6, ap_rival_lag: 0, ptest_err: 0 };
  const trial = async (o, pre) => {
    await db.exec('begin');
    try {
      await setp({ ...QUIET, ...o });
      await q(`update game.route_knowledge k set prior_err = 0, obs_sum = 0 from public.routes r where r.id = k.route_id and r.world_id = $1`, [W]);
      if (pre) await db.exec(pre);
      for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
      return await q(`select h.route_id, h.week, h.price_s::float8 as ps, h.bid_e::float8 as bid,
          (h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as sold
        from public.route_week_history h where h.route_id = $1 and h.sell_week = $2`, [RT, nxt + 4]);
    } finally { await db.exec('rollback'); }
  };
  const same = (a, b) => a.length === b.length && a.every((x) => { const y = b.find((v) => key(v) === key(x)); return y && x.ps === y.ps && x.bid === y.bid && x.sold === y.sold; });
  const top = await trial({ autopilot_skill: 1 }), tested = await trial({}), untested = await trial({}, `delete from public.price_tests`);
  ok('a tested route sells as under an autopilot that knows the market; untested, it does not',
    top.length > 40 && same(top, tested) && !same(top, untested)
    && untested.filter((x) => { const y = top.find((v) => key(v) === key(x)); return y && x.ps !== y.ps; }).length > 10, `${top.length} flight weeks on sale`);

  // ---------- tests that cannot finish ----------
  await db.exec('begin');
  try {
    await as(P1);
    await q(`select public.start_price_test($1, $2)`, [A, R]);
    await q(`select public.set_pricing($1, 'list')`, [A]);
    await as(null);
    const n0 = Number(await one(`select count(*) from public.price_tests where airline_id = $1`, [A]));
    for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
    const left = await q(`select route_id from public.price_tests where airline_id = $1`, [A]);
    ok('a test stops, and teaches nothing, when its airline goes back to the price list; a finished one stays',
      n0 === 2 && left.length === 1 && left[0].route_id === RT, `${n0} before, ${left.length} after`);
  } finally { await as(null); await db.exec('rollback'); }
  await db.exec('begin');
  try {
    await as(P1);
    await q(`select public.start_price_test($1, $2)`, [A, R]);
    await q(`select public.close_route($1, $2)`, [A, R]);
    await as(null);
    for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
    const left = await q(`select route_id from public.price_tests where airline_id = $1`, [A]);
    ok('and when its route closes', left.length === 1 && left[0].route_id === RT, `${left.length} left`);
  } finally { await as(null); await db.exec('rollback'); }

  // ---------- the computer-run airlines ----------
  await db.exec('begin');
  try {
    await q(`update public.airlines set is_ai = true, user_id = null where id = $1`, [B]);
    const d = await day();
    const can = (await q(`select * from game.ptest_routes($1)`, [B]))[0];
    await setp({ bot_ptest_payback: 0 });
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    const off = Number(await one(`select count(*) from public.price_tests where airline_id = $1`, [B]));
    await setp({ bot_ptest_payback: 0.001 });
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    const dear = Number(await one(`select count(*) from public.price_tests where airline_id = $1`, [B]));
    await setp({ bot_ptest_payback: 1e6 });
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    const got = await q(`select * from public.price_tests where airline_id = $1`, [B]);
    ok('a computer-run airline starts a test where its price guesses cost more than the test, through the same function, one at a time',
      can.state === 'open' && can.lost > 0 && off === 0 && dear === 0 && got.length === 1 && got[0].route_id === R2 && got[0].end_week === got[0].start_week + 4,
      `price guesses cost it ${Math.round(can.lost / can.weeks)} a week, the test ${Math.round(can.cost)}`);
    await setp({ bot_skill: 1 });
    await q(`delete from public.price_tests where airline_id = $1`, [B]);
    await q(`select game.ptest_week($1, $2)`, [W, d + 1]);
    ok('and none when it knows every market already', Number(await one(`select count(*) from public.price_tests where airline_id = $1`, [B])) === 0);
  } finally { await db.exec('rollback'); }

  // ---------- reads only, and who may call ----------
  const vol = await q(`select p.proname, p.provolatile from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('price_test', 'start_price_test') order by 1`);
  ok('reading a test only reads', vol.length === 2 && vol[0].provolatile === 's' && vol[1].provolatile === 'v', JSON.stringify(vol));
  const priv = (await q(`select has_function_privilege('anon', 'public.start_price_test(uuid, uuid)', 'execute') as anon,
    has_function_privilege('authenticated', 'public.start_price_test(uuid, uuid)', 'execute') as player,
    has_function_privilege('authenticated', 'game.ptest_week(uuid, int)', 'execute') as engine`))[0];
  ok('signed-in players may call it; nobody else, and not the engine\'s own step', priv.anon === false && priv.player === true && priv.engine === false, JSON.stringify(priv));
}
