// The consultant's list (migration 0074, spec 14.62; stage 1 of spec section 25): everything a consultant can ask is a
// row in a table, the quotes among them, and one server-only function answers, fenced to the report's airline.
export async function checks58(t) {
  const { db, q, one, ok, as } = t;
  await as(null);
  console.log('The consultant\'s list (0074)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };

  // ---------- the list itself ----------
  const rows = await q(`select name, kind, slow, outside_only, call from public.consultant_lookups where active order by sort`);
  const kinds = (k) => rows.filter((x) => x.kind === k).map((x) => x.name);
  // 0078 adds a tenth answer, brief, first on the list; 0081 an eleventh, casebook, for the game's own consultant only;
  // 0088 a twelfth, aircraft_offers (card #132)
  ok('the list holds the eleven answers (nine, and brief since 0078; casebook since 0081; aircraft_offers since 0088), the five quotes, the context and the prompts',
    kinds('data').length === 12 && kinds('data')[0] === 'brief' && kinds('data').includes('casebook') && kinds('quote').join() === 'connection_quote,lever_quote,rm_preview,price_quote,cut_quote'
    && kinds('context').length === 1 && kinds('prompts').length === 1 && rows.filter((x) => x.slow).length === 3, rows.map((x) => x.name).join(', '));
  ok('and it has no gap', (await q(`select name from game.lookup_gaps()`)).length === 0);
  await db.exec('begin');
  try {
    await q(`update public.consultant_lookups set active = false where name = 'lever_quote'`);
    await q(`delete from public.consultant_lookups where name = 'fleet'`);
    await q(`insert into public.consultant_lookups (name, kind, does) values ('no_such_answer', 'data', 'x')`);
    const g = (await q(`select name, why from game.lookup_gaps() order by name`)).map((x) => x.name).join();
    ok('a quote in the register with no look-up, an answer with no row and a row with no answer are each named as a gap', g === 'fleet,lever_quote,no_such_answer', g);
  } finally { await db.exec('rollback'); }

  // ---------- a world with a player on a route and a rival ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1, consultant_open: 1, consultant_quotes_max: 2 });
  const P = '00000000-0000-0000-0000-0000000058a1', P2 = '00000000-0000-0000-0000-0000000058b1', W = '00000000-0000-0000-0000-0000000058f0';
  await q(`insert into auth.users (id) values ($1), ($2) on conflict do nothing`, [P, P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 58', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5874')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5874', 'Asking Air', 'QA', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5874', 'Other Air', 'QB', 'DEL')`);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  const ac2 = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [B, ac2, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  for (let i = 0; i < 15; i++) await q(`select game.run_day($1)`, [W]);

  // ---------- a report starts with the list ----------
  await as(P);
  const st = await one(`select public.consultant_start($1)`, [A]);
  await as(null);
  const lk = st.lookups ?? [];
  ok('a report starts with what the consultant may ask: the answers and the quotes, each with a plain line and its fields',
    lk.length === 16 && lk.every((l) => l.name && l.does && Array.isArray(l.fields)) && !lk.some((l) => ['context', 'prompts'].includes(l.name))
    && !/\{(inr|n|pct):/.test(JSON.stringify(lk)) && lk.find((l) => l.name === 'connection_quote').does.includes('may run 2 quotes'),
    lk.map((l) => l.name).join(', '));
  ok('and with how the report opens and how many quotes may sell forward', st.opening?.ask === 'Write this week\'s report for the airline.'
    && st.opening.read_first.join() === 'brief,actions' && Number(st.max_quotes) === 2, JSON.stringify(st.opening));   // 0078: brief first
  const look = (name, args = {}) => one(`select public.consultant_lookup($1, $2, $3)`, [st.report_id, name, args]);
  const same = JSON.stringify(await look('routes')) === JSON.stringify(await one(`select public.consultant_data($1, 'routes', '{}')`, [st.report_id]));
  ok('an answer asked through the list is the answer of consultant_data', same);

  // ---------- quotes, fenced to the report's airline ----------
  const price = await look('price_quote', { kind: 'close_route', route_id: R });
  const cut = await look('cut_quote', { aircraft_id: ac, kind: 'remove' });
  ok('the cost quotes answer for the airline\'s own route and aircraft', price && !price.error && cut && !cut.error && 'flights' in cut,
    `${JSON.stringify(price).slice(0, 120)} | ${JSON.stringify(cut).slice(0, 120)}`);
  const theirs = await look('connection_quote', { route_id: R2 }), theirAc = await look('cut_quote', { aircraft_id: ac2, kind: 'remove' });
  const badKind = await look('price_quote', { kind: 'wet', route_id: R }), unknown = await look('data_bank', {});
  ok('a rival\'s route or aircraft, a kind that is not offered and a name that is not on the list are refused in words',
    /not one of this airline's routes/.test(theirs.error) && /not one of this airline's aircraft/.test(theirAc.error)
    && /return or close_route/.test(badKind.error) && unknown.error === 'Unknown look-up', JSON.stringify([theirs, theirAc, badKind, unknown]));
  const used = () => one(`select quotes from public.consultant_reports where id = $1`, [st.report_id]);
  ok('none of that counted as a quote that sells forward', Number(await used()) === 0);
  const refused = await look('lever_quote', { route_id: R, weeks: [9999], pct: 20 });
  ok('a quote\'s own refusal comes back as words and is not counted', typeof refused.error === 'string' && refused.error.length > 5 && Number(await used()) === 0, JSON.stringify(refused));
  const week = Number(await one(`select min(week) + 6 from public.route_weeks where route_id = $1 and week > (select (game_day + 6) / 7 + 1 from public.worlds where id = $2)`, [R, W]));
  const conn = await look('connection_quote', { route_id: R });
  const lever = await look('lever_quote', { route_id: R, weeks: [week, week + 1], pct: 20 });
  ok('the card\'s quotes run for the consultant: connections and a moved forecast on the airline\'s route',
    conn && !conn.error && (conn.none === true || Array.isArray(conn.options)) && lever && !lever.error && Number(await used()) === 2,
    `${JSON.stringify(conn).slice(0, 140)} | ${JSON.stringify(lever).slice(0, 140)}`);
  const third = await look('rm_preview', { options: [{ overbook: 'off' }, { overbook: 'standard' }] });
  ok('a third quote that sells forward is refused: a report may run two', /No more quotes/.test(third.error ?? '') && Number(await used()) === 2, JSON.stringify(third).slice(0, 160));
  await q(`update public.consultant_reports set quotes = 0 where id = $1`, [st.report_id]);
  const prev = await look('rm_preview', { options: [{ overbook: 'off' }, { overbook: 'standard' }] });
  ok('the airline-wide preview runs too', prev && !prev.error, JSON.stringify(prev).slice(0, 200));

  // ---------- context and prompts, for a consultant without the playbook as its brief ----------
  const topics = await look('context'), t17 = await look('context', { topic: 17 }), none = await look('context', { topic: 999 });
  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('the playbook is served as numbered topics', Array.isArray(topics) && topics.length >= 12 && topics.some((x) => /Quotes/.test(x.title))
    && t17.text.startsWith('## 17. Quotes') && none.error === 'No such topic'
    && topics.map((x) => x.topic).join() === [...topics.map((x) => x.topic)].sort((a, b) => a - b).join(), topics.map((x) => `${x.topic} ${x.title}`).join(' | ').slice(0, 400));
  const prompts = await look('prompts');
  ok('five ready questions, each naming look-ups that are on the list', prompts.length === 5 && prompts[0].key === 'review'
    && prompts.every((p) => p.ask && p.read_first.every((n) => rows.some((x) => x.name === n))), prompts.map((p) => p.key).join());
  ok('playbook version 12 tells the consultant to run the card\'s quote before recommending a setting (0074)',
    pb.version >= 12 && pb.body.includes('Run the card\'s quote yourself') && pb.body.includes('## 17. Quotes') && !pb.body.includes('You cannot run the card'), `version ${pb.version}`);

  // ---------- who may ask (the checks run as the database's owner, so this reads the grants and the policies) ----------
  const who = (await q(`select has_function_privilege('authenticated', 'public.consultant_lookup(uuid, text, jsonb)', 'execute') as ask,
      has_function_privilege('anon', 'public.consultant_lookup(uuid, text, jsonb)', 'execute') as ask_anon,
      has_function_privilege('authenticated', 'public.lookup_list(boolean)', 'execute') as list,
      has_function_privilege('service_role', 'public.consultant_lookup(uuid, text, jsonb)', 'execute') as server,
      has_table_privilege('authenticated', 'public.consultant_lookups', 'update') as upd,
      (select bool_and(relrowsecurity) from pg_class where oid in ('public.consultant_lookups'::regclass, 'public.consultant_prompts'::regclass)) as rls,
      (select string_agg(tablename || ':' || policyname || ':' || cmd, ',' order by tablename) from pg_policies
        where schemaname = 'public' and tablename in ('consultant_lookups', 'consultant_prompts')) as policies`))[0];
  ok('only the server may ask through the list; a signed-in player can neither ask nor be handed it, and only admins read its rows',
    who.ask === false && who.ask_anon === false && who.list === false && who.server === true && who.upd === false && who.rls === true
    && who.policies === 'consultant_lookups:read_admin:SELECT,consultant_prompts:read_admin:SELECT', JSON.stringify(who));
  ok('the register still misses nothing', (await one(`select count(*)::int from game.register_gaps()`)) === 0);
  await setp({ consultant_open: 0 });
}
