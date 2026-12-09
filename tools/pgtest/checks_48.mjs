// A fresh Test World (migration 0062, spec 14.50): game.open_test_world() keeps the ended one under a numbered name,
// makes the new one as a founded world is made, and the world starts with its first airline.
export async function checks48(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('A fresh Test World (0062)');
  const before = await q(`select id, name, status from public.worlds where name ~ '^Test World'`);
  // a Test World that has ended, as live
  const OLD = '00000000-0000-0000-0000-0000000048f0';
  for (const w of before) await q(`update public.worlds set name = 'Parked ' || id::text where id = $1`, [w.id]);
  await q(`insert into public.worlds (id, name, status, game_day, demand_scale, max_airlines) values ($1, 'Test World', 'running', 700, 0.5, 25)`, [OLD]);
  ok('while a Test World is open or running, none is opened', (await one(`select game.open_test_world()`)) === null
    && Number(await one(`select count(*) from public.worlds where name ~ '^Test World'`)) === 1);
  await q(`update public.worlds set status = 'ended' where id = $1`, [OLD]);
  const ADM = '00000000-0000-0000-0000-0000000048ad';
  await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [ADM]);
  const hadAdmins = await q(`select user_id from public.profiles where is_admin`);
  await q(`update public.profiles set is_admin = false where is_admin`);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 48', true)
    on conflict (user_id) do update set is_admin = true`, [ADM]);
  await q(`insert into auth.users (id) values ('00000000-0000-0000-0000-0000000048a1') on conflict do nothing`);
  const NEW = await one(`select game.open_test_world()`);
  const w = (await q(`select name, status, speed::float8 as speed, max_airlines, demand_scale::float8 as ds, min_players, join_deadline, founder_id, rules, rm, selling, pilots, bot_scale::float8 as bots
    from public.worlds where id = $1`, [NEW]))[0];
  ok('the ended world keeps its data under a numbered name', (await one(`select name from public.worlds where id = $1`, [OLD])) === 'Test World 1');
  ok('the new Test World: a game week an hour, 25 places, India, the computer-run airlines, waiting for its first airline',
    w.name === 'Test World' && w.status === 'setup' && w.speed === 168 && w.max_airlines === 25 && w.ds === 0.5 && w.min_players === 1 && w.join_deadline === null
      && w.founder_id === ADM && w.rules.region === 'india' && w.rules.pace === '1h' && w.bots === 1,
    JSON.stringify([w.speed, w.max_airlines, w.ds, w.min_players, w.rules]));
  // it has every rule value a founded world of the same choices has
  const REF = (await one(`select public.create_world('Reference 48', '{"pace": "1h", "places": "25"}'::jsonb)`)).world_id;
  const diff = await q(`select coalesce(a.key, b.key) as key from (select key, num from public.world_params where world_id = $1) a
    full join (select key, num from public.world_params where world_id = $2) b on a.key = b.key where a.num is distinct from b.num`, [NEW, REF]);
  const np = Number(await one(`select count(*) from public.world_params where world_id = $1`, [NEW]));
  ok('it has every rule value a founded world has', diff.length === 0 && np > 10, `${np} values; differing: ${diff.map((d) => d.key).join()}`);
  const code = await one(`select invite_code from public.world_secrets where world_id = $1`, [NEW]);
  ok('its invite code is made in the database', typeof code === 'string' && code.length === 8);
  await as('00000000-0000-0000-0000-0000000048a1');
  const tap = await one(`select public.world_join_code($1)`, [NEW]);
  await as(null);
  ok('while it waits, a signed-in player can join it from the Worlds screen without typing a code', tap === code);
  ok('a second call opens nothing more', (await one(`select game.open_test_world()`)) === null);
  // the first airline starts it
  const P = '00000000-0000-0000-0000-0000000048a1';
  await as(P);
  const A = await one(`select public.found_airline($1, 'First Air', 'FA', 'BOM')`, [code]);
  await as(null);
  await q(`select game.tick()`);
  const s = (await q(`select status, started_at is not null as started from public.worlds where id = $1`, [NEW]))[0];
  ok('the world starts by itself once its first airline is founded', s.status === 'running' && s.started === true && A != null, JSON.stringify(s));
  ok('a player cannot open one', (await one(`select has_function_privilege('authenticated', 'game.open_test_world()', 'execute')`)) === false);
  // leave the test database as it was
  await as(null);
  for (const id of [NEW, REF, OLD]) await q(`delete from public.worlds where id = $1`, [id]);
  await q(`delete from public.profiles where user_id = $1`, [ADM]);
  for (const x of hadAdmins) await q(`update public.profiles set is_admin = true where user_id = $1`, [x.user_id]);
  for (const x of before) await q(`update public.worlds set name = $2 where id = $1`, [x.id, x.name]);
}
