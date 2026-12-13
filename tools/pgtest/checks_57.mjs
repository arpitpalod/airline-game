// The connections data bank (migration 0072, spec 14.60): what each connection sold, kept; any pair's connections on demand.
export async function checks57(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('The connections data bank (0072)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, ptest_auto: 0 });
  const P = '00000000-0000-0000-0000-0000000057a1', ADMIN = '00000000-0000-0000-0000-0000000057ad', W = '00000000-0000-0000-0000-0000000057f0';
  for (const id of [P, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 57', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 57', 0.15, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5771')`, [W]);
  // A flies Hyderabad to Guwahati and to Kochi; nobody flies Kochi to Guwahati
  await as(P);
  const A = await one(`select public.found_airline('test5771', 'Hub Air', 'HB', 'HYD')`);
  const R = await one(`select public.open_route($1, 'HYD', 'GAU')`, [A]);
  const RP = await one(`select public.open_route($1, 'HYD', 'COK')`, [A]);
  const acs = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [A])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[0], R]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[1] ?? acs[0], RP]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };
  await runTo(3);

  // ---------- before anything connects ----------
  await as(ADMIN);
  const p0 = await one(`select public.data_bank_pairs($1)`, [W]);
  const d0 = await one(`select public.data_bank($1, 'cok', 'gau', $2)`, [W, (await week()) + 6]);
  const pairOf = (l, a, b) => (l ?? []).find((x) => x.a === a && x.b === b);
  ok('the list: the two sectors flown; Kochi to Guwahati joined by nobody, though one airline\'s two routes could', p0.pairs.length === 2
    && pairOf(p0.by_nobody, 'COK', 'GAU')?.airlines === 1 && !pairOf(p0.by_connection, 'COK', 'GAU') && p0.by_nobody_all >= 1, JSON.stringify([p0.by_connection, p0.by_nobody]));
  const c0 = d0.conn;
  ok('a pair nobody flies has its truth and its connections: the rule, the pair\'s own fare, who could, every airport it could go through',
    Number(d0.travellers?.this_week?.all ?? d0.travellers?.week?.all ?? 1) > 0 && c0.rule.times_direct_at_most === 1.7 && c0.rule.cut_at_most === 0.5 && c0.rule.cut_per_empty_share === 1 && c0.rule.cheapest_nonstop === null
    && c0.rule.pair_fare === c0.rule.reference_fare && c0.sold.length === 0 && c0.offered.length === 1 && c0.offered[0].change_at === 'HYD' && c0.offered[0].both_sell === false
    && c0.through.airports > 3 && c0.through.largest.length > 3 && c0.through.largest.length <= 12,
    JSON.stringify({ rule: c0.rule, offered: c0.offered, n: c0.through.airports }));
  const near = c0.through.largest;
  ok('busiest airport first, none over 1.7 times direct, each with its fare (80% of the pair\'s) and the travellers it would win as the only way',
    near.every((x) => x.times_direct <= 1.7 && x.times_direct >= 1 && x.fare === c0.rule.pair_fare && x.fare_deepest === Math.round((1 - c0.rule.cut_at_most) * c0.rule.pair_fare)
      && x.wins_pct > 0 && x.wins_pct_deepest > x.wins_pct && x.wins_pct_deepest < 100)
    && near.some((x) => x.change_at === 'HYD') && Math.max(...near.map((x) => x.wins_pct)) > Math.min(...near.map((x) => x.wins_pct)),
    near.map((x) => `${x.change_at} ${x.times_direct} ${x.wins_pct}%`).join(' | '));
  const far = await one(`select public.data_bank($1, 'del', 'ccu', $2)`, [W, (await week()) + 6]);
  ok('the same for a pair no route touches', far.conn.through.airports > 5 && far.conn.offered.length === 0 && far.conn.sold.length === 0, `${far.conn.through.airports} airports`);

  // ---------- both routes sell connections: the engine keeps what each connection sold ----------
  await as(P);
  await q(`select public.set_network($1, $2, true)`, [A, R]);
  await q(`select public.set_network($1, $2, true)`, [A, RP]);
  await as(null);
  const w = await week();
  await runTo(w + 6);
  const kept = (await q(`select count(*)::int as rows, count(distinct week)::int as weeks, min(hub) as hub, min(a) as a, min(b) as b,
      sum(bk_b + bk_l + bk_u) as n, sum(rev1) as rev1, sum(rev2) as rev2, bool_and(r1 = $2 and r2 = $3) as routes
    from public.connection_weeks where world_id = $1`, [W, RP, R]))[0];
  const legs = (await q(`select (select sum(coalesce(bk_cx, 0)) from public.route_weeks where route_id = $1) as n1, (select sum(coalesce(rev_cx, 0)) from public.route_weeks where route_id = $1) as m1,
      (select sum(coalesce(rev_cx, 0)) from public.route_weeks where route_id = $2) as m2`, [RP, R]))[0];
  const rel = (a, b) => Math.abs(Number(a) - Number(b)) / Math.max(1, Math.abs(Number(b)));
  ok('one row per airline, pair, airport and flight week, a year of flight weeks ahead', kept.rows === kept.weeks && kept.weeks > 40 && kept.hub === 'HYD' && kept.a === 'COK' && kept.b === 'GAU' && kept.routes === true,
    JSON.stringify(kept));
  ok('its travellers and each route\'s money are what the two routes\' own books say', Number(kept.n) > 10 && rel(kept.n, legs.n1) < 0.001 && rel(kept.rev1, legs.m1) < 0.001 && rel(kept.rev2, legs.m2) < 0.001,
    `${Number(kept.n).toFixed(1)} travellers against ${Number(legs.n1).toFixed(1)}; money ${Math.round(kept.rev1)} and ${Math.round(kept.rev2)} against ${Math.round(legs.m1)} and ${Math.round(legs.m2)}`);

  // ---------- the data bank shows it ----------
  await as(ADMIN);
  const now = await week();
  const p1 = await one(`select public.data_bank_pairs($1)`, [W]);
  const d1 = await one(`select public.data_bank($1, 'COK', 'GAU', $2)`, [W, now + 3]);
  const leg = await one(`select public.data_bank($1, 'HYD', 'GAU', $2)`, [W, now + 3]);
  ok('the list now has the pair under joined by connection only', pairOf(p1.by_connection, 'COK', 'GAU')?.airlines === 1 && !pairOf(p1.by_nobody, 'COK', 'GAU'), JSON.stringify(p1.by_connection));
  const s1 = d1.conn.sold[0];
  ok('the pair\'s page: who sells the connection, through where, how many this flight week and the last four flown, at what fare',
    d1.conn.sold.length === 1 && s1.airline === 'HB' && s1.change_at === 'HYD' && s1.week > 0 && s1.last4 > 0 && s1.last4_money > 0
    && s1.week_fare >= 0.49 * d1.conn.rule.pair_fare && s1.week_fare <= d1.conn.rule.pair_fare && d1.conn.offered[0].both_sell === true, JSON.stringify(s1));
  const f1 = leg.conn.flows[0];
  ok('a sector\'s page: the pairs that flowed over it, and the money it took for them', leg.conn.flows.length === 1 && f1.pair === 'COK-GAU' && f1.change_at === 'HYD'
    && rel(f1.travellers, s1.last4) < 0.001 && f1.money_here > 0 && f1.money_here < s1.last4_money, JSON.stringify(f1));

  // ---------- who may read ----------
  await as(P);
  await fails('a player cannot read the data bank', `select public.data_bank('${W}', 'COK', 'GAU', ${now + 3})`, /Admins only/);
  await as(null);
  const pol = (await q(`select policyname from pg_policies where schemaname = 'public' and tablename = 'connection_weeks' order by 1`)).map((x) => x.policyname).join();
  ok('each airline reads its own rows, admins all, nobody writes', pol === 'read_admin,read_own'
    && (await one(`select has_table_privilege('authenticated', 'public.connection_weeks', 'insert')`)) === false
    && (await one(`select has_function_privilege('authenticated', 'game.truth_connections(uuid, text, text, integer)', 'execute')`)) === false);
  ok('the register still misses nothing', (await one(`select count(*)::int from game.register_gaps()`)) === 0);

  await setp({ sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
