// Connections as a route's second card, with each setting's money shown first (migration 0069, spec 14.57): the named
// settings, the quote against the engine's own selling, that it changes nothing, who may ask, the register and the playbook.
export async function checks55(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('Connections: each setting\'s money before it is chosen (0069)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  // autopilot knows every market here, so a quote and the engine sell to the same travellers
  await setp({ sale_weeks: 52, autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, ptest_auto: 0 });
  const P = '00000000-0000-0000-0000-0000000055a1', P2 = '00000000-0000-0000-0000-0000000055b1', W = '00000000-0000-0000-0000-0000000055f0';
  for (const id of [P, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 55', 0.15, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5569')`, [W]);
  // A flies Hyderabad to Guwahati and to Kochi (thin enough to fly with seats to spare): Kochi to Guwahati through Hyderabad is a connection. B flies Kochi to Guwahati nonstop.
  await as(P);
  const A = await one(`select public.found_airline('test5569', 'Hub Air', 'HB', 'HYD')`);
  const R = await one(`select public.open_route($1, 'HYD', 'GAU')`, [A]);
  const RP = await one(`select public.open_route($1, 'HYD', 'COK')`, [A]);
  const acs = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [A])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[0], R]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[1] ?? acs[0], RP]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5569', 'Straight Air', 'SG', 'COK')`);
  const RB = await one(`select public.open_route($1, 'COK', 'GAU')`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };
  await runTo(4);   // a few weeks of selling and flying first

  // ---------- the named settings ----------
  const opts = await q(`select key, name, line, network, conn_pct, conn_share from public.conn_options order by sort`);
  const def = (await q(`select network, conn_pct, conn_share from public.route_plans where route_id = $1`, [R]))[0];
  ok('four named settings; Balanced is what a route has had since 0039, and a route starts on Nonstop only',
    opts.map((o) => o.key).join() === 'nonstop,locals,balanced,feed' && opts[0].network === false
    && Number(opts[2].conn_pct) === Number(def.conn_pct) && Number(opts[2].conn_share) === Number(def.conn_share) && def.network === false
    && opts.every((o) => o.line.length > 10 && o.line.length < 90), JSON.stringify(def));

  // ---------- nothing to choose without a partner selling connections ----------
  await as(P);
  const none = await one(`select public.connection_quote($1, $2)`, [A, R]);
  await q(`select public.set_network($1, $2, true)`, [A, RP]);   // the partner route sells connections, Balanced
  const snap = async () => JSON.stringify(await q(`select (select row_to_json(p) from public.route_plans p where p.route_id = $1) as plan,
    (select round(sum(rev_e + rev_b)::numeric, 2) from public.route_weeks where airline_id = $2) as rev,
    (select round(sum(bk_be + bk_l + bk_u + bk_b + coalesce(bk_cx, 0))::numeric, 3) from public.route_weeks where airline_id = $2) as sold,
    (select count(*) from public.route_week_plans) as plans, (select count(*) from public.news where world_id = $3) as news`, [R, A, W]));
  const before = await snap();
  const t0 = Date.now();
  const qt = await one(`select public.connection_quote($1, $2)`, [A, R]);
  const ms = Date.now() - t0;
  const after = await snap();
  await as(P2);
  const lone = await one(`select public.connection_quote($1, $2)`, [B, RB]);
  await as(P);
  ok('no connection can be made while the airline\'s other route through the airport sells nonstop only, or there is none',
    none.none === true && Number(none.others) === 1 && lone.none === true && Number(lone.others) === 0, `${JSON.stringify(none)} ${JSON.stringify(lone)}`);
  const o = Object.fromEntries((qt.options ?? []).map((x) => [x.key, x]));
  const v0 = await week() + 1;
  ok(`the quote: each setting's money on the route and on the airline's other routes, for the next four flight weeks (${ms} ms)`,
    qt.options?.length === 4 && qt.options.map((x) => x.key).join() === 'nonstop,locals,balanced,feed' && qt.now === 'nonstop'
    && qt.weeks[0] === v0 && qt.weeks[1] === v0 + 3 && Number(qt.ask) > 0 && ms < 30000
    && qt.options.every((x) => Number(x.route) > 0 && Number(x.others) > 0 && Number(x.total) === Number(x.route) + Number(x.others)),
    JSON.stringify(qt.options));
  ok('Nonstop only carries no connecting travellers; the more seats they may have, the more of them come',
    Number(o.nonstop.connecting) === 0 && Number(o.locals.connecting) > 0
    && Number(o.balanced.connecting) >= Number(o.locals.connecting) && Number(o.feed.connecting) >= Number(o.balanced.connecting),
    [o.nonstop, o.locals, o.balanced, o.feed].map((x) => x.connecting).join(' '));
  // 0073: a setting is now only a share of the seats, so two settings earn the same wherever neither runs out of seats
  ok('selling connections changes the money, on this route and on the others', new Set(qt.options.map((x) => x.total)).size >= 2
    && Number(o.feed.route) !== Number(o.nonstop.route) && Number(o.feed.others) !== Number(o.nonstop.others),
    qt.options.map((x) => `${x.key} ${x.route}+${x.others}`).join(' | '));
  ok('asking changes nothing', before === after);

  // ---------- against the engine: save Feed the network and fly the four weeks ----------
  const feed = opts[3];
  await q(`select public.set_network($1, $2, true, $3, $4)`, [A, R, feed.conn_pct, feed.conn_share]);
  const again = await one(`select public.connection_quote($1, $2)`, [A, R]);
  await as(null);
  await runTo(v0 + 4);
  const real = (await q(`select 2 * sum(rev_e + rev_b) as rev, 2 * sum(coalesce(bk_cx, 0)) as cx from public.route_weeks where route_id = $1 and week between $2 and $3`, [R, v0, v0 + 3]))[0];
  const realO = Number(await one(`select 2 * sum(rev_e + rev_b) from public.route_weeks where route_id = $1 and week between $2 and $3`, [RP, v0, v0 + 3]));
  const rel = (a, b) => Math.abs(Number(a) - Number(b)) / Math.max(1, Math.abs(Number(b)));
  ok('once saved the route is on that setting, and the quote names it', again.now === 'feed'
    && (await one(`select network and conn_pct = $2 and conn_share = $3 from public.route_plans where route_id = $1`, [R, feed.conn_pct, feed.conn_share])) === true);
  ok('what the four weeks then earn and carry is what the quote said for that setting, closely',
    rel(o.feed.route, real.rev) < 0.1 && rel(o.feed.others, realO) < 0.1 && rel(o.feed.connecting, real.cx) < 0.25 && Number(real.cx) > 0,
    `route ${o.feed.route} quoted, ${Math.round(real.rev)} earned; others ${o.feed.others}, ${Math.round(realO)}; connecting ${o.feed.connecting}, ${Math.round(real.cx)}`);

  // ---------- who may ask ----------
  await as(P2);
  await fails('only the airline\'s owner asks for its quote', `select public.connection_quote('${A}', '${R}')`, /not your airline/i);
  await as(P);
  await fails('and only for a route of its own that is open', `select public.connection_quote('${A}', '${RB}')`, /That route is not open/);
  await as(null);

  // ---------- on the price list too ----------
  // There the fare never rises with a seat's worth, so on busy weeks a connection's share of it does not cover the seat
  // and the engine keeps connections closed: the quote must say the same as the engine then does.
  await as(P);
  await q(`select public.set_pricing($1, 'list')`, [A]);
  const ql = await one(`select public.connection_quote($1, $2)`, [A, R]);
  await as(null);
  const w1 = await week() + 1;
  const cxOf = async () => Number(await one(`select 2 * sum(coalesce(bk_cx, 0)) from public.route_weeks where route_id = $1 and week between $2 and $3`, [R, w1, w1 + 3]));
  const cx0 = await cxOf();
  await runTo(w1 + 4);
  const cx1 = await cxOf(), lf = Object.fromEntries(ql.options.map((x) => [x.key, x])).feed;
  ok('an airline whose fares are on the price list gets the quote too, and it says what the engine then sells',
    ql.options?.length === 4 && ql.now === 'feed' && ql.weeks[0] === w1 && Math.abs(Number(lf.connecting) - cx1) <= Math.max(3, 0.25 * cx1),
    `connecting: ${cx0} sold before, ${lf.connecting} quoted, ${cx1} flown; ${JSON.stringify(ql.options.map((x) => [x.key, x.total, x.connecting]))}`);

  // ---------- a route that does not fly yet ----------
  await as(P);
  const RN = await one(`select public.open_route($1, 'HYD', 'BLR')`, [A]);
  const early = await one(`select public.connection_quote($1, $2)`, [A, RN]);
  await as(null);
  ok('a route with no flights in the next four weeks has nothing to quote yet', early.none === true && early.wait === true, JSON.stringify(early));

  // ---------- the register and the playbook ----------
  const row = (await q(`select consultant, why_not from public.player_actions where fn = 'connection_quote'`))[0];
  const sn = await one(`select does from public.player_actions where fn = 'set_network'`);
  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('the register lists the quote, names the four settings on the action that saves one, and misses nothing',
    row && row.consultant === false && /changes nothing/.test(row.why_not) && /Feed the network \(0\.6\)/.test(sn)
    && (await one(`select count(*)::int from game.register_gaps()`)) === 0);
  ok('playbook version 8 says how to choose a connections setting', pb.version >= 8 && pb.body.includes('## 14. Connections over a route'), `version ${pb.version}`);

  await setp({ sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
