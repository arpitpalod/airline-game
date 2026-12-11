// The register of what a player can do, and the consultant reading it (migration 0065, spec 14.53, principle 14).
export async function checks51(t) {
  const { db, q, one, ok, as, fails } = t;
  await as(null);
  console.log('The register of what a player can do (0065)');

  // ---------- the register covers everything, and says only what is true of the functions ----------
  const gaps = await q(`select fn from game.register_gaps()`);
  const n = (await q(`select count(*)::int as rows, count(*) filter (where consultant)::int as offered from public.player_actions`))[0];
  ok('every function a signed-in player can call that may change something has a row', gaps.length === 0 && n.rows >= 39,   // 42 with 0065; three went with their functions in 0067
    `${n.rows} rows, ${n.offered} the consultant may recommend; without a row: ${gaps.map((x) => x.fn).join(', ') || 'none'}`);
  await db.exec('begin');
  try {
    await db.exec(`create function public.set_something_new(p_airline uuid, p_x int) returns void language sql as 'select'; grant execute on function public.set_something_new(uuid, int) to authenticated`);
    const g = await q(`select fn from game.register_gaps()`);
    ok('a new function of that kind without a row is named as a gap', g.length === 1 && g[0].fn === 'set_something_new');
  } finally { await db.exec('rollback'); }
  const stale = await q(`select a.fn from public.player_actions a where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.proname = a.fn)`);
  const bad = await q(`with f as (select a.fn, x ->> 'arg' as arg from public.player_actions a, jsonb_array_elements(a.fields) x),
      p as (select p.proname, unnest(p.proargnames) as arg, generate_subscripts(p.proargnames, 1) as i, p.pronargs, p.pronargdefaults
              from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public')
    select 'no such parameter' as why, f.fn, f.arg from f where not exists (select 1 from p where p.proname = f.fn and p.arg = f.arg)
    union all
    select 'a required parameter is not a field', p.proname, p.arg from p join public.player_actions a on a.fn = p.proname and a.consultant
     where p.arg <> 'p_airline' and p.i <= p.pronargs - p.pronargdefaults and not exists (select 1 from f where f.fn = p.proname and f.arg = p.arg)`);
  ok('every row is a real function; every field is one of its parameters; every parameter an offered action must have is a field',
    stale.length === 0 && bad.length === 0, JSON.stringify([...stale, ...bad]));
  const offered = await one(`select public.action_list(true)`), all = await one(`select public.action_list(false)`);
  const names = {};
  for (const a of offered) for (const f of a.fields) (names[f.name] ??= new Set()).add(JSON.stringify([f.type, f.values ?? null]));
  const says = offered.every((a) => [...a.say.matchAll(/\{(\w+)\}/g)].every((m) => a.fields.some((f) => f.name === m[1])));
  ok('a field name means one thing across the offered actions, and each sentence names only its own fields',
    Object.values(names).every((s) => s.size === 1) && says, Object.entries(names).filter(([, s]) => s.size > 1).map(([k]) => k).join());
  const study = offered.find((a) => a.fn === 'route_study'), style = offered.find((a) => a.fn === 'set_op_style');
  const styles = (await q(`select key from public.op_styles order by key`)).map((x) => x.key).sort().join();
  ok('the game\'s own values and choices are written in when it is read: a study\'s prices, the operating styles',
    study.does.includes('₹5 lakh') && study.does.includes('₹40 lakh') && !/\{(inr|n|pct):/.test(JSON.stringify(all))
    && style.fields[0].values.map((v) => v[0]).sort().join() === styles && style.fields[0].values.every((v) => v[1] && v[1] !== v[0]),
    style.fields[0].values.map((v) => v[1]).join(', '));
  await db.exec('begin');
  try {
    await q(`update public.game_params set num = 750000 where key = 'study_quick_inr'`);
    ok('and they follow the game value', (await one(`select public.action_list(true)`)).find((a) => a.fn === 'route_study').does.includes('₹7.5 lakh'));
    await q(`update public.player_actions set does = does || ' {inr:no_such_value}' where fn = 'borrow'`);
    await fails('a text naming a game value that does not exist is refused', `select public.action_list(false)`, /does not exist: no_such_value/);
  } finally { await db.exec('rollback'); }
  ok('the consultant is offered the selling levers built since 0052, the studies and connections; not what players are refused',
    ['set_pricing', 'set_rm_network', 'set_forecast', 'set_network', 'route_study', 'hub_study', 'set_rotation'].every((f) => offered.some((a) => a.fn === f))
    && !['set_fares', 'set_pilot_policy', 'start_price_test', 'lever_quote', 'set_strategy', 'set_rm_route', 'set_rm_weeks'].some((f) => offered.some((a) => a.fn === f))
    && all.filter((a) => !a.consultant).every((a) => a.why_not), `${offered.length} offered of ${all.length}`);

  // ---------- who may read and write ----------
  const P = '00000000-0000-0000-0000-0000000051a1';
  await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [P]);
  await as(P);
  const mine = await one(`select public.action_list(true)`);
  await as(null);
  const wr = (await q(`select has_table_privilege('authenticated', 'public.player_actions', 'update') as upd,
    (select relrowsecurity from pg_class where oid = 'public.player_actions'::regclass) as rls,
    (select string_agg(cmd, ',') from pg_policies where schemaname = 'public' and tablename = 'player_actions') as policies`))[0];
  ok('a player reads the list the app shows and cannot write the register (the app test tries as a real player)',
    mine.length === offered.length && wr.upd === false && wr.rls === true && wr.policies === 'SELECT', JSON.stringify(wr));

  // ---------- the consultant ----------
  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('playbook version 4: the levers come from the look-up; tickets a year ahead, the price list, autopilot as the airline\'s own team; no list of its own',
    pb.version >= 4 && pb.body.includes('Call the look-up actions first') && pb.body.includes('price list') && pb.body.includes('revenue management team')
    && !pb.body.includes('26 weeks') && !pb.body.includes('set_maint_plan: payg'), `version ${pb.version}, ${pb.body.length} characters`);

  // a world with a player on two routes and a rival, some weeks flown, learning on
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1, consultant_open: 1 });
  const P2 = '00000000-0000-0000-0000-0000000051b1', W = '00000000-0000-0000-0000-0000000051f0';
  await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 51', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5165')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5165', 'Zed Words Air', 'ZW', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5165', 'Quux Rival Air', 'QR', 'DEL')`);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  while (Number(await one(`select count(*) from public.route_week_scores where route_id = $1`, [R])) < 5) await q(`select game.run_day($1)`, [W]);
  await as(P);
  const st = await one(`select public.consultant_start($1)`, [A]);
  await as(null);
  ok('a report starts with the actions the consultant may recommend, from the register', Array.isArray(st.actions) && st.actions.length === offered.length
    && st.actions.every((a) => a.fn && a.title && a.does && Array.isArray(a.fields)) && st.playbook === pb.body);
  const look = (tool, args = {}) => one(`select public.consultant_data($1, $2, $3)`, [st.report_id, tool, args]);
  const la = await look('actions');
  ok('the actions look-up: what it may recommend, and what else a player can do, to advise on in words',
    la.recommend.length === offered.length && la.advise_in_words_only.length === all.length - offered.length && la.advise_in_words_only.every((x) => x.what && x.why));
  const ls = await look('selling');
  const lr = ls.routes.find((x) => x.route_id === R);
  ok('the selling look-up: autopilot learning, the airline\'s settings with their evidence, and each route\'s last four flown weeks against what they could have earned, by cause',
    ls.autopilot_learns === true && ls.airline.pricing === 'autopilot' && ls.airline.could > 0 && ls.routes.length === 1 && lr.from === 'BOM' && lr.to === 'DEL'
    && lr.flight_weeks_flown >= 5 && lr.last_4_flown.could >= lr.last_4_flown.earned && lr.last_4_flown.earned > 0
    && ['forecast', 'price', 'rivals', 'ways'].every((k) => typeof lr.gap_by_cause[k] === 'number') && ['running', 'done'].includes(lr.trying_out_fares)
    && Array.isArray(lr.own_forecast_weeks),
    `earned ${lr.last_4_flown.earned} of ${lr.last_4_flown.could}; by cause ${JSON.stringify(lr.gap_by_cause)}; trying out fares: ${lr.trying_out_fares}`);
  const lc = await look('chair', { route_id: R });
  ok('the chair look-up is the route\'s chair', lc.score.earned === lr.last_4_flown.earned && lc.capacity.seats_week > 0 && lc.capacity.rival_seats_a_week.length === 1 && lc.capacity.rival_seats_a_week[0] > 0);
  const lx = await look('chair', { route_id: R2 });
  ok('not for a rival\'s route', lx.error === 'Not one of this airline\'s routes');
  const sent = JSON.stringify([la, ls, lc, st.actions]);
  ok('nothing a player wrote reaches Claude through them: no airline\'s name', !sent.includes('Zed Words') && !sent.includes('Quux Rival') && lc.capacity.rivals === undefined);
  ok('the older look-ups still answer, and an unknown one is refused', (await look('routes')).length === 1 && (await look('no_such')).error === 'Unknown look-up no_such');
  await q(`select public.consultant_finish($1, false, null, 0, 0, 0, 0, 'check')`, [st.report_id]);

  // an action as the app runs it: the register's fields give the function's parameters
  const fc = offered.find((a) => a.fn === 'set_forecast');
  const wk = Number(await one(`select max(week) from public.route_week_scores where route_id = $1`, [R])) + 6;
  const args = { route_id: R, weeks: [wk, wk + 1], pct: 20 };
  const params = Object.fromEntries(fc.fields.map((f) => [f.arg, args[f.name]]));
  await as(P);
  await q(`select public.set_forecast($1, $2, $3, $4)`, [A, params.p_route, params.p_weeks, params.p_pct]);
  await as(null);
  ok('an offered action runs with the parameters its fields name', (await q(`select week from public.route_week_plans where route_id = $1 and demand_pct = 20 order by week`, [R])).map((x) => x.week).join() === `${wk},${wk + 1}`
    && (await one(`select public.consultant_data($1, 'selling', '{}')`, [await one(`insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr) values ($1, $2, $3, 1, 0) returning id`, [A, W, P])])).routes[0].own_forecast_weeks.length === 2);
  await setp({ consultant_open: 0 });

  const priv = (await q(`select has_function_privilege('authenticated', 'game.register_gaps()', 'execute') as gaps,
    has_function_privilege('anon', 'public.action_list(boolean)', 'execute') as anon, has_table_privilege('anon', 'public.player_actions', 'select') as anon_table,
    has_function_privilege('authenticated', 'public.consultant_data(uuid, text, jsonb)', 'execute') as data`))[0];
  ok('who may call: the list for signed-in players, the look-ups for the server only', priv.gaps === false && priv.anon === false && priv.anon_table === false && priv.data === false, JSON.stringify(priv));
}
