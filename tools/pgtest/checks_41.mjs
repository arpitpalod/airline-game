// Old week-by-week detail moves to files (migration 0055, spec 14.43): what the database offers the archive function
// (history_next, history_take, history_done), the record of files, the scheduler's hourly call and the Admin figures.
// The edge function itself and file storage are covered by the app test (tools/localstack).
export async function checks41(t) {
  const { q, one, ok, as, fails, w11Params } = t;
  await as(null);
  console.log('Old week-by-week detail moves to files (0055)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000041a1', P2 = '00000000-0000-0000-0000-0000000041b1', ADMIN = '00000000-0000-0000-0000-0000000041c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 41', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ('Test 41', 0.5, 25, false, 0, true, 'v2', 0) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test4100' from w returning world_id`);
  await as(P1);
  const A = await one(`select public.found_airline('test4100', 'File Air', 'FL', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4100', 'Paper Air', 'PP', 'DEL')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  await as(P1);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [A, R]);
  await as(P2);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  while (await day() < 43) await q(`select game.run_day($1)`, [W]);   // seven weeks of selling
  const now = Number(await one(`select game.week_of($1)`, [await day()]));
  const mine = `from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = '${W}'`;
  const first = Number(await one(`select min(h.week) ${mine}`));

  // ---------- what is ready ----------
  const none = await one(`select public.history_next(50) -> 0 -> 'world' is null and not exists (select 1 from jsonb_array_elements(public.history_next(50)) e where e ->> 'world' = $1)`, [W]);
  ok('with a game year to keep, nothing in a young world is ready to move', none === true);
  await q(`update public.game_params set num = 2 where key = 'history_keep_weeks'`);
  const next = (await one(`select public.history_next(50)`)).filter((e) => e.world === W);
  const counts = await q(`select h.week, count(*)::int as n ${mine} and h.week < $1 group by h.week order by h.week`, [now - 2]);
  ok('flight weeks flown more than the keep ago are ready, oldest first, with their row counts', next.length === counts.length && next.length >= 2 && next[0].week === first
    && next.every((e, i) => e.week === counts[i].week && e.rows === counts[i].n) && next[next.length - 1].week === now - 3, JSON.stringify(next.map((e) => [e.week, e.rows])));
  const one1 = (await one(`select public.history_next(1)`));
  ok('a call takes only as many as asked, and the game value by default', one1.length === 1
    && (await one(`select jsonb_array_length(public.history_next())`)) <= Number(await one(`select num from public.game_params where key = 'history_batch'`)));

  // ---------- a flight week as text ----------
  const wk = next[0].week, n = next[0].rows;
  const take = await one(`select public.history_take($1, $2)`, [W, wk]);
  const lines = take.csv.trimEnd().split('\n'), head = lines[0].split(',');
  const cols = (await q(`select a.attname from pg_attribute a where a.attrelid = 'public.route_week_history'::regclass and a.attnum > 0 and not a.attisdropped order by a.attnum`)).map((r) => r.attname);
  ok('the text has a heading line and one line per row', take.rows === n && lines.length === n + 1 && take.csv.endsWith('\n'), `${take.rows} rows, ${lines.length} lines`);
  ok('the heading names the airline, the airports and every column of the table, in order', head.slice(0, 3).join(',') === 'airline,origin,dest' && head.slice(3).join(',') === cols.join(','), head.slice(0, 8).join(','));
  const row = (await q(`select h.* ${mine} and h.week = $1 and r.id = $2 order by h.sell_week limit 1`, [wk, R]))[0];
  const l1 = lines[1].split(','), f = (name) => l1[head.indexOf(name)];
  ok('each line has every field, and the first is that route\'s first week of selling as kept', lines.slice(1).every((l) => l.split(',').length === head.length)
    && f('airline') === 'FL' && f('origin') === 'BOM' && f('dest') === 'DEL' && f('route_id') === R && Number(f('week')) === wk && Number(f('sell_week')) === row.sell_week
    && Number(f('price_s')) === row.price_s && Math.abs(Number(f('b_ls')) - Number(row.b_ls)) < 1e-3 && f('saver_open') === String(row.saver_open) && f('policy') === row.policy
    && f('fare_min') === '', lines[1].slice(0, 110));
  ok('a week with no rows gives no text', (await one(`select public.history_take($1, 1)`, [W])).csv === null);

  // ---------- rows go only when the file is whole ----------
  const total0 = Number(await one(`select count(*) ${mine}`));
  await fails('a count that differs from the database\'s removes nothing', `select public.history_done('${W}', ${wk}, ${n - 1}, 1000, 'x/y.csv.gz')`, /nothing was removed/);
  await fails('a week that is not old enough is refused', `select public.history_done('${W}', ${now - 1}, 10, 1000, 'x/y.csv.gz')`, /not old enough/);
  await fails('a file without a size or a path is refused', `select public.history_done('${W}', ${wk}, ${n}, 0, '')`, /is needed/);
  ok('and every row is still there', Number(await one(`select count(*) ${mine}`)) === total0);
  const path = `${W}/week_${String(wk).padStart(5, '0')}.csv.gz`;
  const done = await one(`select public.history_done($1, $2, $3, 4321, $4)`, [W, wk, n, path]);
  const after = (await q(`select (select count(*) ${mine}) as total, (select count(*) ${mine} and h.week = $1) as gone,
      (select count(*) from public.route_weeks where world_id = '${W}' and week = $1 and flown_e is not null) as flight_weeks`, [wk]))[0];
  ok('with the right count exactly that flight week\'s rows are removed', done.removed === n && Number(after.total) === total0 - n && Number(after.gone) === 0, `${n} of ${total0} rows`);
  ok('the flight week itself, with its totals and results, stays', Number(after.flight_weeks) === 2);
  const file = (await q(`select rows, bytes, path, moved_at is not null as at from public.history_files where world_id = $1 and week = $2`, [W, wk]))[0];
  ok('the file is on record: rows, size and where it is', file && file.rows === n && file.bytes === 4321 && file.path === path && file.at, JSON.stringify(file));
  const next2 = (await one(`select public.history_next(50)`)).filter((e) => e.world === W);
  ok('the next call starts at the following week', next2.length === next.length - 1 && next2[0].week === wk + 1);

  // ---------- who may call ----------
  const priv = (await q(`select r.rolname, bool_and(has_function_privilege(r.rolname, f.oid, 'execute')) as all_, bool_or(has_function_privilege(r.rolname, f.oid, 'execute')) as any_
      from pg_roles r cross join pg_proc f where r.rolname in ('anon', 'authenticated', 'service_role')
       and f.pronamespace = 'public'::regnamespace and f.proname in ('history_next', 'history_take', 'history_done') group by 1 order by 1`));
  ok('only the service role may call the three functions', priv.length === 3 && priv[0].any_ === false && priv[1].any_ === false && priv[2].all_ === true, JSON.stringify(priv));
  const pol = await q(`select policyname, cmd, qual from pg_policies where schemaname = 'public' and tablename = 'history_files'`);
  ok('admins read the record of files; nobody writes it from the app', pol.length === 1 && pol[0].cmd === 'SELECT' && /is_admin/.test(pol[0].qual)
    && Number(await one(`select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name = 'history_files'
                          and grantee in ('anon', 'authenticated') and privilege_type <> 'SELECT'`)) === 0);

  // ---------- the scheduler's call and the Admin figures ----------
  await q(`select game.history_call()`);
  const tick = await one(`select prosrc from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'game' and p.proname = 'tick'`);
  ok('the scheduler asks once an hour, and the call is harmless where it cannot be made', /history_call\(\)/.test(tick) && /minute from now\(\)\)::int = 23/.test(tick)
    && (await one(`select value from game.settings where key = 'functions_url'`)).endsWith('/functions/v1'));
  await as(P1);
  await fails('a player cannot read the storage figures', `select public.admin_storage()`, /Admins only/);
  await as(ADMIN);
  const st = await one(`select public.admin_storage()`);
  await as(null);
  const hrows = Number(await one(`select count(*) from public.route_week_history`));
  ok('an admin sees the database against its limit, the rows kept and the files written', st.database_bytes > 0 && st.database_limit_bytes === 500 * 1024 * 1024
    && st.files_limit_bytes === 1024 * 1024 * 1024 && st.history_rows === hrows && st.history_bytes > 0 && st.keep_weeks === 2
    && st.files >= 1 && st.files_rows >= n && st.files_bytes >= 4321 && st.ready_weeks >= next2.length && st.last_file_at !== null,
    JSON.stringify({ ...st, database_bytes: undefined, history_bytes: undefined }));

  // ---------- nothing else notices ----------
  await as(ADMIN);
  const d = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, wk]);
  await as(null);
  const fl = d.airlines.find((x) => x.code === 'FL');
  ok('the data bank still answers for a moved flight week: results there, week-by-week rows gone', fl && fl.flown && fl.flown.economy > 0 && Array.isArray(fl.history) && fl.history.length === 0,
    JSON.stringify(fl && fl.flown));
  await q(`update public.game_params set num = 52 where key = 'history_keep_weeks'`);
}
