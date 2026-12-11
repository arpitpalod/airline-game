// Autopilot on a route, with its health (migration 0066, spec 14.54): the figure against the score's own rows, the
// bands, what autopilot is doing, who may read it, and what the consultant is given.
export async function checks52(t) {
  const { db, q, one, ok, as, fails } = t;
  await as(null);
  console.log('Autopilot on a route, with its health (0066)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1, ptest_min_flown: 4, ptest_weeks: 4, health_green: 3, health_red: 10 });
  const P = '00000000-0000-0000-0000-0000000052a1', P2 = '00000000-0000-0000-0000-0000000052b1', W = '00000000-0000-0000-0000-0000000052f0';
  for (const id of [P, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 52', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5266')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5266', 'Health Air', 'HA', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5266', 'Other Air', 'OT', 'DEL')`);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, R2]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const scored = async () => Number(await one(`select count(*) from public.route_week_scores where route_id = $1`, [R]));
  while (await scored() < 2) await q(`select game.run_day($1)`, [W]);

  const ap = async (route = null) => { await as(P); try { return await one(`select public.autopilot($1, $2)`, [A, route]); } finally { await as(null); } };
  const a2 = await ap();
  ok('with two flown weeks the figure is of those two', a2.learns === true && a2.pricing === 'autopilot' && a2.green === 3 && a2.red === 10 && a2.routes.length === 1
    && a2.routes[0].weeks === 2 && a2.routes[0].lost != null && a2.routes[0].fares === 'early' && a2.routes[0].fares_in === 2 && a2.routes[0].started === 'none',
    JSON.stringify({ weeks: a2.routes[0].weeks, lost: a2.routes[0].lost, fares: a2.routes[0].fares, in: a2.routes[0].fares_in }));
  while (await scored() < 6) await q(`select game.run_day($1)`, [W]);

  // ---------- the figure, against the score's own rows ----------
  const a = await ap(), r = a.routes[0];
  const own = (await q(`with s as (select s.*, dense_rank() over (order by s.week desc) as k from public.route_week_scores s where s.route_id = $1)
    select count(*)::int as weeks, sum(coalesce(c_fc, 0))::float8 as fc, sum(coalesce(c_ps, 0))::float8 as ps, sum(coalesce(c_rv, 0))::float8 as rv, sum(could)::float8 as could
      from s where k <= 4`, [R]))[0];
  const lost = Math.round(1000 * (own.fc + own.ps + own.rv) / own.could) / 10;
  ok('health is the forecast, price and rivals causes of the last four flown weeks out of what they could have earned, in rupees per 100',
    r.route_id === R && r.weeks === 4 && Math.abs(r.lost - lost) < 0.051 && Math.abs(r.lost_week - (own.fc + own.ps + own.rv) / 4) <= 1
    && Math.abs(r.by.forecast - own.fc / 4) <= 1 && Math.abs(r.by.price - own.ps / 4) <= 1 && Math.abs(r.by.rivals - own.rv / 4) <= 1,
    `${r.lost} lost in every 100 (${lost} from the rows), ${r.lost_week} a week; by cause ${JSON.stringify(r.by)}`);
  const band = (x) => (x < 3 ? 'green' : x <= 10 ? 'orange' : 'red');
  ok('its band follows the two cut-offs', r.band === band(r.lost), `${r.lost}: ${r.band}`);
  await db.exec('begin');
  try {
    await setp({ health_green: r.lost + 1, health_red: r.lost + 2 });
    const g = (await ap()).routes[0].band;
    await setp({ health_green: Math.max(0, r.lost - 2), health_red: Math.max(0.5, r.lost - 1) });
    const rd = (await ap()).routes[0].band;
    await setp({ health_green: Math.max(0, r.lost - 1), health_red: r.lost + 1 });
    ok('and the cut-offs are game values', g === 'green' && rd === 'red' && (await ap()).routes[0].band === 'orange', `${g}, ${rd}`);
  } finally { await db.exec('rollback'); await as(null); }
  ok('the small chart is the same figure for each flown week with the three before it, ending at today\'s',
    r.trend.length === 6 && r.trend.every((p, i) => p.length === 2 && (i === 0 || p[0] > r.trend[i - 1][0])) && Math.abs(r.trend[5][1] - r.lost) < 0.051, JSON.stringify(r.trend));

  // ---------- what it is doing ----------
  const pt = (await q(`select start_week, end_week from public.price_tests where route_id = $1`, [R]))[0];
  const nxt = Math.floor((Number(await one(`select game_day from public.worlds where id = $1`, [W])) + 6) / 7) + 1;
  ok('what it is doing: flight weeks flown, what its forecast started from, and where trying out fares stands',
    r.flown >= 6 && r.started === 'none' && pt && r.fares === 'running' && r.fares_done === nxt - pt.start_week && r.fares_weeks === 4,
    `${r.flown} flown, started from ${r.started}, fares ${r.fares} ${r.fares_done} of ${r.fares_weeks}`);
  await as(P);
  const RN = await one(`select public.open_route($1, 'BOM', 'GOI', (select round(ref_fare)::int from public.markets where a = 'BOM' and b = 'GOI'))`, [A]);
  await as(null);
  const an = await ap();
  const rn = an.routes.find((x) => x.route_id === RN);
  ok('a route not yet flown has no figure and no band, and comes last', an.routes.length === 2 && an.routes[1].route_id === RN && rn.weeks === 0 && rn.lost === null
    && rn.band === null && rn.lost_week === null && rn.trend.length === 0 && rn.fares === 'early' && rn.fares_in === 4);
  const one1 = await ap(R);
  ok('asked for one route, it gives that one', one1.routes.length === 1 && one1.routes[0].route_id === R && one1.routes[0].lost === r.lost);

  // ---------- when there is nothing to show ----------
  await db.exec('begin');
  try {
    await q(`select public.set_pricing($1, 'list')`, [A]);
    const l = await ap();
    await q(`select public.set_pricing($1, 'autopilot')`, [A]);
    await setp({ autopilot_skill: 1 });
    const k = await ap();
    ok('nothing on the price list, and nothing where autopilot knows every market', l.pricing === 'list' && l.routes.length === 0 && l.learns === true && k.learns === false && k.routes.length === 0);
  } finally { await db.exec('rollback'); await as(null); }

  // ---------- who may read ----------
  await as(P2);
  await fails('another player\'s airline is refused', `select public.autopilot('${A}')`, /Not your airline/);
  await as(P);
  await fails('and another airline\'s route', `select public.autopilot('${A}', '${R2}')`, /Not your route/);
  await as(null);
  const priv = (await q(`select has_function_privilege('anon', 'public.autopilot(uuid, uuid)', 'execute') as anon,
    has_function_privilege('authenticated', 'public.autopilot(uuid, uuid)', 'execute') as player,
    (select provolatile from pg_proc where proname = 'autopilot' and pronamespace = 'public'::regnamespace) as vol,
    (select count(*)::int from game.register_gaps()) as gaps`))[0];
  ok('signed-in players only; it reads and changes nothing, so the register needs no row for it', priv.anon === false && priv.player === true && priv.vol === 's' && priv.gaps === 0, JSON.stringify(priv));

  // ---------- the consultant ----------
  await setp({ consultant_open: 1 });
  await as(P);
  const st = await one(`select public.consultant_start($1)`, [A]);
  await as(null);
  const ls = await one(`select public.consultant_data($1, 'selling', '{}')`, [st.report_id]);
  const lr = ls.routes.find((x) => x.route_id === R).not_knowing_the_market;
  ok('the consultant\'s selling look-up carries each route\'s health, and its playbook (from version 5) says what it means',
    lr.rupees_lost_in_100 === r.lost && lr.band === r.band && lr.a_week === r.lost_week && lr.forecast_started_from === 'none'
    && ls.routes.find((x) => x.route_id === RN).not_knowing_the_market.band === null
    && st.playbook.includes('## 12. How well autopilot knows a route') && Number(await one(`select max(version) from public.consultant_playbook where active`)) >= 5);
  await q(`select public.consultant_finish($1, false, null, 0, 0, 0, 0, 'check')`, [st.report_id]);
  await setp({ consultant_open: 0 });
}
