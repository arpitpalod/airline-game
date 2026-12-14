// The consultant's door and passes (migration 0075, spec 14.63; stage 2 of spec section 25): a key made by an admin
// for the own airline opens the list to a consultant outside the game; every call is checked against the pass, fenced
// to its airline, counted against the day and logged. The MCP side (the edge function) is in the app test.
export async function checks59(t) {
  const { db, q, one, ok, as } = t;
  await as(null);
  console.log('The consultant\'s door and passes (0075)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const err = async (sql, args) => { try { await q(sql, args); return ''; } catch (e) { return String(e.message); } };

  // ---------- a world with an admin on a route and another player ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1, door_passes_max: 3, door_calls_day: 300, door_quotes_day: 10 });
  const P = '00000000-0000-0000-0000-0000000059a1', P2 = '00000000-0000-0000-0000-0000000059b1', W = '00000000-0000-0000-0000-0000000059f0';
  await q(`insert into auth.users (id) values ($1), ($2) on conflict do nothing`, [P, P2]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Door admin', true), ($2, 'Door player', false)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [P, P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 59', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5975')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5975', 'Asking Air', 'QA', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5975', 'Other Air', 'QB', 'DEL')`);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  const ac2 = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [B, ac2, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  for (let i = 0; i < 8; i++) await q(`select game.run_day($1)`, [W]);

  // ---------- making a pass ----------
  await as(P2);
  const notAdmin = await err(`select public.admin_pass_create($1)`, [B]);
  await as(P);
  const notOwn = await err(`select public.admin_pass_create($1)`, [B]);
  ok('only an admin opens a door, and only to the own airline', /Admins only/.test(notAdmin) && /only to your own airline/.test(notOwn), `${notAdmin} | ${notOwn}`);
  const made = await one(`select public.admin_pass_create($1, $2)`, [A, '  My own Claude  ']);
  const key = made.key;
  const pass = (await q(`select * from public.consultant_passes where id = $1`, [made.pass_id]))[0];
  const days = (new Date(pass.ends_at) - new Date(pass.made_at)) / 864e5;
  ok('a pass comes with its key and address once, lasts 30 days and keeps the owner\'s label',
    /^door_[0-9a-f]{64}$/.test(key) && made.address.endsWith('/functions/v1/door') && !made.address.includes(key) && Math.abs(days - 30) < 0.01 && pass.label === 'My own Claude'
    && pass.airline_id === A && pass.world_id === W && pass.made_by === P, `${made.address} · ${days.toFixed(2)} days · ${pass.label}`);
  const kept = (await q(`select (select count(*)::int from game.pass_keys where key_hash = $1) as plain,
      (select count(*)::int from game.pass_keys where key_hash = game.pass_hash($1) and length(key_hash) = 64) as hashed,
      (select count(*)::int from public.consultant_passes c where to_jsonb(c)::text like '%' || $1 || '%') as in_pass`, [key]))[0];
  ok('the database keeps only the key\'s hash', kept.plain === 0 && kept.hashed === 1 && kept.in_pass === 0, JSON.stringify(kept));
  const two = await one(`select public.admin_pass_create($1, 'second')`, [A]);
  const three = await one(`select public.admin_pass_create($1, 'third')`, [A]);
  const fourth = await err(`select public.admin_pass_create($1, 'fourth')`, [A]);
  ok('an airline has three doors open at most', /already has 3 doors open/.test(fourth), fourth);
  await q(`select public.admin_pass_end($1)`, [three.pass_id]);
  const again = await err(`select public.admin_pass_end($1)`, [three.pass_id]);
  await as(null);

  // ---------- what the door opens ----------
  const o = await one(`select public.door_open($1)`, [key]);
  const names = o.lookups.map((l) => l.name);
  const said = JSON.stringify(o);
  ok('a key opens the whole list (the answers, the quotes, the context and the ready questions), the brief and the topics',
    o.airline_code === 'QA' && names.length === 17 && names[0] === 'brief' && names.includes('context') && names.includes('prompts') && names.includes('connection_quote')
    && o.prompts.length === 5 && o.topics.length >= 19 && /allows 10 a day/.test(o.brief) && !/\{(inr|n|pct):/.test(said),
    `${names.length} look-ups, ${o.prompts.length} questions, ${o.topics.length} topics`);
  ok('nothing a player typed goes through: no airline name, no label, no key', !said.includes('Asking Air') && !said.includes('My own Claude') && !said.includes(key));
  const call = (name, args = {}, k = key) => one(`select public.door_call($1, $2, $3)`, [k, name, args]);
  const count = async () => (await q(`select day_calls, day_quotes, calls from public.consultant_passes where id = $1`, [made.pass_id]))[0];

  // ---------- answers, fenced to the pass's airline ----------
  const routes = await call('routes');
  const same = await one(`select public.consultant_data($1, 'routes', '{}'::jsonb)`, [made.pass_id]);
  ok('an answer through the door is the airline\'s own, as the in-game consultant reads it',
    JSON.stringify(routes) === JSON.stringify(same) && JSON.stringify(routes).includes(R) && !JSON.stringify(routes).includes(R2), `${JSON.stringify(routes).length} characters`);
  const own = await call('price_quote', { kind: 'close_route', route_id: R });
  const fences = [await call('price_quote', { kind: 'close_route', route_id: R2 }), await call('cut_quote', { kind: 'remove', aircraft_id: ac2 }),
                  await call('no_such_thing'), await call('chair', { route_id: R2 })];
  ok('a cost is quoted for the own route; a rival\'s route or aircraft and a name not on the list are refused in words',
    own.refund_inr !== undefined && /not one of this airline's routes/.test(fences[0].error) && /not one of this airline's aircraft/.test(fences[1].error)
    && fences[2].error === 'Unknown look-up' && typeof fences[3].error === 'string', JSON.stringify(fences).slice(0, 300));
  const topics = await call('context'), topic0 = await call('context', { topic: 0 }), ready = await call('prompts');
  ok('the context comes as topics and the ready questions as a list', topics.length >= 18 && topic0.text.length > 20 && topic0.title === 'How to work' && ready.length === 5,
    `${topics.length} topics, topic 0 is ${topic0.text?.length} characters, ${ready.length} questions`);

  // ---------- the day's limits ----------
  await setp({ door_quotes_day: 1 });
  const before = await count();
  const refused = await call('lever_quote', { route_id: R, weeks: [9999], pct: 20 });
  const mid = await count();
  const q1 = await call('connection_quote', { route_id: R });
  const q2 = await call('connection_quote', { route_id: R });
  const after = await count();
  ok('a quote that sells forward counts against the day, a refused one does not, and the next is turned away',
    typeof refused.error === 'string' && mid.day_quotes === before.day_quotes && q1.error === undefined && after.day_quotes === 1
    && /No more quotes that sell forward through this door today/.test(q2.error), `${JSON.stringify(refused)} | ${JSON.stringify(q1).slice(0, 80)} | ${q2.error}`);
  await setp({ door_calls_day: after.day_calls });
  const full = await call('overview');
  await q(`update public.consultant_passes set day = day - 1 where id = $1`, [made.pass_id]);
  const next = await call('overview'), fresh = await count();
  ok('a pass answers so many look-ups a day, and starts again the next day',
    /answered its most for today/.test(full.error) && next.cash_inr !== undefined && fresh.day_calls === 1 && fresh.day_quotes === 0 && fresh.calls === after.calls + 1,
    `${full.error} | then ${JSON.stringify(fresh)}`);
  await setp({ door_calls_day: 300, door_quotes_day: 10 });

  // ---------- the log ----------
  const log = (await q(`select count(*)::int as n, count(*) filter (where refused is not null)::int as no, count(*) filter (where detail is not null)::int as hidden,
      count(*) filter (where to_jsonb(d)::text like '%' || $2 || '%')::int as keys, bool_and(airline_id = $3) as own, min(chars) as least
      from public.door_log d where pass_id = $1`, [made.pass_id, key, A]))[0];
  ok('every call through the door is logged with what was asked and how much came back, never the key',
    log.n === 14 && log.no === 6 && log.hidden === 0 && log.keys === 0 && log.own === true && log.least > 0, JSON.stringify(log));
  await q(`update public.door_log set at = now() - interval '400 days' where id = (select min(id) from public.door_log where pass_id = $1)`, [made.pass_id]);
  await q(`select game.prune_logs()`);
  ok('the log is kept as long as the other logs', (await one(`select count(*)::int from public.door_log where pass_id = $1`, [made.pass_id])) === 13);

  // ---------- closing a door ----------
  const wrong = await err(`select public.door_open($1)`, ['door_' + 'a'.repeat(64)]);
  const ended = await err(`select public.door_call($1, 'overview')`, [three.key]);
  await q(`update public.consultant_passes set ends_at = now() - interval '1 minute' where id = $1`, [two.pass_id]);
  const late = await err(`select public.door_open($1)`, [two.key]);
  ok('a wrong key, an ended pass and a pass past its date are all closed doors',
    /door is closed/.test(wrong) && /door is closed/.test(ended) && /door is closed/.test(late) && /No such open door/.test(again), `${wrong} | ${ended} | ${late} | ${again}`);

  // ---------- who may do what (the checks run as the database's owner, so this reads the grants and the policies) ----------
  const who = (await q(`select has_function_privilege('authenticated', 'public.door_call(text, text, jsonb)', 'execute') as call,
      has_function_privilege('anon', 'public.door_call(text, text, jsonb)', 'execute') as call_anon,
      has_function_privilege('authenticated', 'public.door_open(text)', 'execute') as open,
      has_function_privilege('anon', 'public.door_open(text)', 'execute') as open_anon,
      has_function_privilege('service_role', 'public.door_call(text, text, jsonb)', 'execute') and has_function_privilege('service_role', 'public.door_open(text)', 'execute') as server,
      has_function_privilege('authenticated', 'game.lookup_core(uuid, uuid, text, jsonb)', 'execute') as core,
      has_table_privilege('authenticated', 'game.pass_keys', 'select') as keys,
      has_table_privilege('authenticated', 'public.consultant_passes', 'insert') or has_table_privilege('authenticated', 'public.consultant_passes', 'update') as write,
      (select bool_and(relrowsecurity) from pg_class where oid in ('public.consultant_passes'::regclass, 'public.door_log'::regclass)) as rls,
      (select string_agg(tablename || ':' || policyname || ':' || cmd, ',' order by tablename) from pg_policies
        where schemaname = 'public' and tablename in ('consultant_passes', 'door_log')) as policies`))[0];
  ok('only the server reaches the door\'s two calls; no player reads a key or writes a pass; an owner reads the own passes and admins the log',
    who.call === false && who.call_anon === false && who.open === false && who.open_anon === false && who.server === true && who.core === false
    && who.keys === false && who.write === false && who.rls === true && who.policies === 'consultant_passes:read_own:SELECT,door_log:read_admin:SELECT', JSON.stringify(who));
  ok('the register and the list still miss nothing',
    (await one(`select count(*)::int from game.register_gaps()`)) === 0 && (await one(`select count(*)::int from game.lookup_gaps()`)) === 0);
}
