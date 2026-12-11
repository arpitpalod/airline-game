// The old selling screens go, and their functions with them (migration 0067, spec 14.55): what is gone, the forecast
// standing by itself, a new route selling the airline's way, who reads What works where, the register and the playbook.
export async function checks53(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('The old selling screens go (0067)');
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P = '00000000-0000-0000-0000-0000000053a1', P2 = '00000000-0000-0000-0000-0000000053b1', W = '00000000-0000-0000-0000-0000000053f0';
  for (const id of [P, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 53', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5367')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5367', 'Plain Air', 'PL', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [A, R]);
  await as(P2);
  const B = await one(`select public.found_airline('test5367', 'Other Air', 'OH', 'DEL')`);
  const RB = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);

  // ---------- what is gone ----------
  const gone = ['public.set_strategy(uuid,uuid,text)', 'public.set_rm_route(uuid,uuid,text,integer)', 'public.set_rm_weeks(uuid,uuid,integer,integer,jsonb)',
    'public.rm_week(uuid,uuid,integer)', 'public.rm_alerts(uuid,uuid)'];
  const left = [];
  for (const f of gone) if ((await one(`select to_regprocedure($1) is not null`, [f])) === true) left.push(f);
  ok('a route\'s own way of selling, overbooking and Saver closing, the week sheet with its levers and the flight weeks to look at are gone', left.length === 0, left.join(', '));
  ok('no function of the same names is left for a signed-in player', Number(await one(`select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('set_strategy', 'set_rm_route', 'set_rm_weeks', 'rm_week', 'rm_alerts')`)) === 0);

  // ---------- one way of selling, the airline's ----------
  await as(P);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await q(`select public.set_rm_network($1, 'top')`, [A]);
  const R2 = await one(`select public.open_route($1, 'BOM', 'BLR')`, [A]);
  await as(null);
  ok('the airline\'s way is on every open route, and a route opened afterwards takes it from its first day',
    (await one(`select string_agg(pl.strategy, ',' order by pl.route_id = $2) from public.route_plans pl where pl.route_id in ($1, $2)`, [R, R2])) === 'top,top'
    && (await one(`select overbook is null and saver_days is null from public.route_plans where route_id = $1`, [R2])) === true);
  ok('an airline that never chose sells Balanced on a new route', (await one(`select strategy from public.route_plans where route_id = $1`, [RB])) === 'balanced');
  const bot = await one(`select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'game' and p.proname = 'route_plan_new'
    and p.prosrc like '%game.bot_pick(al.code)%' and p.prosrc like '%n.policy%'`);
  ok('a computer-run airline\'s new route still sells its own way (the trigger asks it first)', bot === 1);

  // ---------- the forecast, by itself ----------
  const v0 = Number(await one(`select (game_day + 6) / 7 + 1 from public.worlds where id = $1`, [W]));
  await as(P);
  const n = Number(await one(`select public.set_forecast($1, $2, array[$3::int, $4::int, $4::int], 20)`, [A, R, v0 + 3, v0 + 5]));
  await as(null);
  const rows = await q(`select week, demand_pct, policy, overbook, saver_days, fare_min, fare_max from public.route_week_plans where route_id = $1 order by week`, [R]);
  ok('a forecast for chosen flight weeks: one row a week, holding the forecast and nothing else', n === 2 && rows.length === 2
    && rows[0].week === v0 + 3 && rows[1].week === v0 + 5 && rows.every((x) => x.demand_pct === 20 && x.policy == null && x.overbook == null
      && x.saver_days == null && x.fare_min == null && x.fare_max == null), JSON.stringify(rows));
  await as(P);
  await q(`select public.set_forecast($1, $2, array[$3::int], -10)`, [A, R, v0 + 3]);
  await q(`select public.set_forecast($1, $2, array[$3::int], 0)`, [A, R, v0 + 5]);
  await as(null);
  const after = await q(`select week, demand_pct from public.route_week_plans where route_id = $1 order by week`, [R]);
  ok('set again it replaces the week\'s forecast; 0 hands the week back to autopilot (no row)', after.length === 1 && after[0].week === v0 + 3 && after[0].demand_pct === -10, JSON.stringify(after));
  await as(P);
  await fails('a week already sold for the last time is refused, in plain words', `select public.set_forecast('${A}', '${R}', array[${v0 - 1}], 10)`, /The forecast can be set for flight weeks \d+ to \d+/);
  await fails('and a week beyond the sale', `select public.set_forecast('${A}', '${R}', array[${v0 + 52}], 10)`, /The forecast can be set for flight weeks/);
  await fails('one to twelve flight weeks', `select public.set_forecast('${A}', '${R}', array[${Array.from({ length: 13 }, (_, i) => v0 + i).join(',')}], 10)`, /one to twelve/);
  await fails('from -50% to +100%', `select public.set_forecast('${A}', '${R}', array[${v0 + 2}], 150)`, /-50% to \+100%/);
  await fails('only on the airline\'s own open routes', `select public.set_forecast('${A}', '${RB}', array[${v0 + 2}], 10)`, /That route is not open/);
  await as(P2);
  await fails('and only by its owner', `select public.set_forecast('${A}', '${R}', array[${v0 + 2}], 10)`, /not your airline/i);
  await q(`select public.set_pricing($1, 'list')`, [B]);
  await fails('not while fares are on the price list', `select public.set_forecast('${B}', '${RB}', array[${v0 + 2}], 10)`, /price list/);
  await as(null);

  // the engine takes the forecast at the next selling, as before
  while (Number(await one(`select (game_day + 6) / 7 + 1 from public.worlds where id = $1`, [W])) === v0) await q(`select game.run_day($1)`, [W]);
  const h = await q(`select week, demand_pct, by_hand from public.route_week_history where route_id = $1 and sell_week = $2 and week in ($3, $4) order by week`, [R, v0, v0 + 3, v0 + 5]);
  ok('the week\'s selling runs with the forecast set by hand, and without it where it was handed back',
    h.length === 2 && h[0].demand_pct === -10 && h[0].by_hand === true && h[1].demand_pct === 0 && h[1].by_hand === false, JSON.stringify(h));

  // ---------- What works where: the computer-run airlines' own ----------
  const pol = await q(`select policyname, qual from pg_policies where schemaname = 'public' and tablename = 'sector_insights'`);
  ok('What works where is read by game admins only', pol.length === 1 && /is_admin/.test(pol[0].qual), JSON.stringify(pol));
  ok('the consultant no longer reads it, and the engine still does', (await one(`select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = 'consultant_data' and p.prosrc like '%sector_insights%'`)) === 0
    && (await one(`select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'game' and p.proname in ('bot_selling', 'sell_insights') and p.prosrc like '%sector_insights%'`)) === 2);

  // ---------- the register and the playbook ----------
  const offered = await one(`select public.action_list(true)`);
  const all = await one(`select public.action_list(false)`);
  ok('the register lists none of the dropped actions, and misses none that is left',
    ![...offered, ...all].some((a) => ['set_strategy', 'set_rm_route', 'set_rm_weeks'].includes(a.fn))
    && (await one(`select count(*)::int from game.register_gaps()`)) === 0
    && offered.some((a) => a.fn === 'set_rm_network' && /a route has none of its own/.test(a.does)), `${offered.length} offered`);
  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('playbook version 6: a costly way of selling is put right for the whole airline', pb.version >= 6
    && pb.body.includes('for the whole airline (set_rm_network)') && !pb.body.includes('set_strategy') && !pb.body.includes('set_rm_route')
    && !pb.body.includes('what_works_where'), `version ${pb.version}`);

  await q(`update public.game_params set num = 26 where key = 'sale_weeks'`);
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
