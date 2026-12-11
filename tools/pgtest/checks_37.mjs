// Logs for troubleshooting (migration 0051, spec 14.39): every decision by every airline alike, what the app saw go wrong,
// and the scheduler's runs.
export async function checks37(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('Logs: every decision, app events, the scheduler\'s runs (0051)');
  const ADMIN = '00000000-0000-0000-0000-0000000037a1', P = '00000000-0000-0000-0000-0000000037b1';
  for (const id of [ADMIN, P]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 37', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling)
    values ('Test 37', 0.5, 25, false, 0, true) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3700' from w returning world_id`);
  await as(P);
  const A = await one(`select public.found_airline('test3700', 'Log Air', 'LG', 'BOM')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const log = (where, p = []) => q(`select * from public.activity_log where world_id = '${W}' and ${where} order by id`, p);

  // ---------- a player's decision ----------
  await as(P);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL')`, [A]);
  await q(`select public.set_rm_network($1, 'fill')`, [A]);   // 0067: the way of selling is the whole airline's
  await as(null);
  const mine = await log(`airline_id = $1 and action in ('public.open_route', 'public.set_rm_network')`, [A]);
  const ins = mine.find((x) => x.tbl === 'public.routes' && x.op === 'insert');
  const st = mine.find((x) => x.tbl === 'public.route_plans' && x.op === 'update');
  ok('a player\'s action is recorded: who, the airline, the function, the row and what changed', ins && ins.user_id === P && ins.api_role === 'authenticated'
    && ins.is_bot === false && ins.changes.origin === 'BOM' && ins.changes.dest === 'DEL' && ins.row_key.id === R
    && st && st.changes.strategy?.[1] === 'fill' && st.via.includes('public.set_rm_network'),
    ins ? `${ins.action}, ${JSON.stringify(st?.changes)}` : 'none');
  ok('the launch fee it paid is recorded with it, in the same transaction', mine.some((x) => x.tbl === 'public.airline_finance' && x.tx === ins?.tx && x.changes.cash_inr));

  // ---------- the computer-run airlines, recorded the same way ----------
  for (let i = 0; i < 14; i++) await q(`select game.run_day($1)`, [W]);
  const bots = await q(`select l.action, count(*)::int n from public.activity_log l where l.world_id = $1 and l.is_bot group by 1 order by 2 desc`, [W]);
  const botOpen = (await log(`is_bot and action = 'public.open_route' and tbl = 'public.routes' and op = 'insert'`))[0];
  ok('the computer-run airlines\' decisions are recorded as the players\' are: their routes opened through the same function',
    botOpen && botOpen.user_id === null && botOpen.api_role === null && botOpen.changes.origin && botOpen.via.includes('game.run_day'),
    bots.map((b) => `${b.action} ${b.n}`).join(', '));
  ok('their own choices too (game.bot_*), with the chain that called them', bots.some((b) => /^game\.bot_/.test(b.action ?? '')));
  const engine = Number(await one(`select count(*) from public.activity_log where world_id = $1 and action is null and 'game.run_day' = any (via)`, [W]));
  const cashDays = Number(await one(`select count(*) from public.activity_log where airline_id = $1 and tbl = 'public.airline_finance' and action is null`, [A]));
  ok('the engine\'s bookkeeping is not recorded: no day\'s cash, brand or selling', engine === 0 && cashDays === 0, `${engine} engine rows`);

  // ---------- game values and secrets ----------
  await as(ADMIN);
  await q(`select public.admin_set_param('log_keep_days', 91)`);
  await as(null);
  const gp = (await q(`select * from public.activity_log where tbl = 'public.game_params' and row_key->>'key' = 'log_keep_days' order by id desc limit 1`))[0];
  ok('an admin\'s change of a game value: who, from and to', gp && gp.user_id === ADMIN && Number(gp.changes.num[0]) === 90 && Number(gp.changes.num[1]) === 91
    && gp.action === 'public.admin_set_param', gp ? JSON.stringify(gp.changes) : 'none');
  await q(`update public.game_params set num = 90 where key = 'log_keep_days'`);
  const byHand = (await q(`select * from public.activity_log where tbl = 'public.game_params' and row_key->>'key' = 'log_keep_days' order by id desc limit 1`))[0];
  ok('a change by hand (a migration, SQL) is recorded with no function', byHand.action === null && byHand.user_id === null && Number(byHand.changes.num[1]) === 90);
  await q(`update public.world_secrets set invite_code = 'newcode37' where world_id = $1`, [W]);
  const sec = (await log(`tbl = 'public.world_secrets'`)).pop();
  ok('an invite code is recorded as changed, never its value', sec && sec.changes.invite_code === '(hidden)'
    && Number(await one(`select count(*) from public.activity_log where changes::text like '%newcode37%' or changes::text like '%test3700%'`)) === 0);

  // ---------- what the app saw go wrong ----------
  await as(P);
  ok('the app records a refused action with the message the player saw', await one(`select public.log_event('refused', 'set_rm_network',
    $1, 'The world is paused', '{"page": "#/route/x", "build": "b1"}')`, [{ p_airline: A, p_route: R, p_invite: 'test3700', p_password: 'x' }]) === true);
  const ev = (await q(`select * from public.app_events where user_id = $1 order by id desc limit 1`, [P]))[0];
  ok('with the player, airline, world and page; invite codes and passwords hidden', ev.airline_id === A && ev.world_id === W && ev.fn === 'set_rm_network'
    && ev.args.p_invite === '(hidden)' && ev.args.p_password === '(hidden)' && ev.args.p_route === R && ev.detail.page === '#/route/x', JSON.stringify(ev.args));
  const other = await one(`select id from public.airlines where world_id = $1 and is_ai limit 1`, [W]);
  await q(`select public.log_event('failed', 'set_rm_network', $1, 'Failed to fetch')`, [{ p_airline: other }]);
  ok('another airline named in the arguments is not taken as the player\'s', (await q(`select airline_id from public.app_events where user_id = $1 order by id desc limit 1`, [P]))[0].airline_id === null);
  await fails('only the join function records join attempts', `select public.log_event('join', 'join', '{}', 'ok')`, /Only the join function/);
  await fails('an unknown kind is refused', `select public.log_event('oops')`, /Unknown kind/);
  await as(null);
  ok('the join function records an attempt (never the code)', await one(`select public.log_event('join', 'join', '{"world_found": false}', 'not valid')`) === true);
  await q(`update public.game_params set num = 2 where key = 'log_anon_per_hour'`);
  await q(`select set_config('request.jwt.claims', '{"role": "anon"}', false)`);
  const anon = [];
  for (let i = 0; i < 3; i++) anon.push(await one(`select public.log_event('crash', 'join screen', null, 'boom', '{"stack": "x"}')`));
  await as(null);
  await q(`update public.game_params set num = 30 where key = 'log_anon_per_hour'`);
  ok('before sign-in, events are capped for everyone together each hour', anon.join() === 'true,true,false', anon.join());

  // ---------- who reads them ----------
  const seen = async (uid) => {
    await as(uid); await q(`set role authenticated`);
    const n = await q(`select (select count(*) from public.activity_log)::int a, (select count(*) from public.app_events)::int e,
      (select count(*) from public.engine_runs)::int r`);
    await q(`reset role`); await as(null);
    return n[0];
  };
  const sp = await seen(P), sa = await seen(ADMIN);
  ok('admins read the logs; players read none, not even their own', sp.a + sp.e + sp.r === 0 && sa.a > 0 && sa.e > 0, `player ${JSON.stringify(sp)}, admin ${JSON.stringify(sa)}`);
  await as(P); await q(`set role authenticated`);
  await fails('nobody writes a log row directly', `insert into public.activity_log (tbl, op) values ('x', 'insert')`, /permission denied/);
  await q(`reset role`); await as(null);

  // ---------- the scheduler's runs ----------
  const others = (await q(`update public.worlds set status = 'paused' where status = 'running' and id <> $1 returning id`, [W])).map((x) => x.id);
  const due = async () => q(`update public.worlds w set paused_seconds = 0, started_at = now() - make_interval(secs => game.clock_seconds(w, w.game_day + 7)) - interval '1 second' where id = $1`, [W]);
  const d0 = Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  await due();
  await q(`select game.tick()`);
  const run = (await q(`select * from public.engine_runs where world_id = $1 order by id desc limit 1`, [W]))[0];
  ok('each run of the scheduler is recorded: the days and how long each took', run && run.days === 7 && run.from_day === d0 && run.to_day === d0 + 7
    && run.day_ms.length === 7 && run.ms === run.day_ms.reduce((s, x) => s + x, 0) && run.error === null, run ? `${run.days} days, ${run.ms} ms` : 'none');
  await q(`create function public._boom37() returns trigger language plpgsql as $$ begin raise exception 'boom 37'; end $$`);
  await q(`create trigger _boom37 before update of game_day on public.worlds for each row when (new.game_day = ${d0 + 10}) execute function public._boom37();`);
  await due();
  await q(`select game.tick()`);
  const bad = (await q(`select * from public.engine_runs where world_id = $1 order by id desc limit 1`, [W]))[0];
  await q(`drop trigger _boom37 on public.worlds`);
  await q(`drop function public._boom37()`);
  ok('a run that fails records the days it played, the error, its SQL state and where it happened', bad && bad.days === 2 && bad.error === 'boom 37'
    && bad.sqlstate === 'P0001' && /run_day/.test(bad.context) && Number(await one(`select game_day from public.worlds where id = $1`, [W])) === d0 + 9,
    bad ? `${bad.days} days, ${bad.error}, ${bad.context?.split('\n').length} lines of context` : 'none');
  if (others.length) await q(`update public.worlds set status = 'running' where id = any($1)`, [others]);

  // ---------- kept 90 days ----------
  await q(`insert into public.activity_log (at, tbl, op) values (now() - interval '91 days', 'old', 'insert'), (now() - interval '89 days', 'recent', 'insert')`);
  await q(`insert into public.app_events (at, kind) values (now() - interval '91 days', 'crash')`);
  await q(`insert into public.engine_runs (at, world_id) values (now() - interval '91 days', $1)`, [W]);
  await q(`select game.prune_logs()`);
  ok('logs older than 90 days are pruned, the rest kept', Number(await one(`select count(*) from public.activity_log where tbl in ('old', 'recent')`)) === 1
    && Number(await one(`select count(*) from public.app_events where at < now() - interval '90 days'`)) === 0
    && Number(await one(`select count(*) from public.engine_runs where at < now() - interval '90 days'`)) === 0);
}
