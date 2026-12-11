// The result of a forecast set by hand, once its flight week has flown (migration 0068, spec 14.56): the row against the
// engine's own figures, the line in the feed, who reads it, the chair's count and what the consultant is given.
export async function checks54(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('The result of a forecast set by hand (0068)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  // learning on, and a weekly swing: autopilot's forecast and what comes both differ from the market's expected week
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1, demand_noise_sd: 0.04 });
  const P = '00000000-0000-0000-0000-0000000054a1', P2 = '00000000-0000-0000-0000-0000000054b1', W = '00000000-0000-0000-0000-0000000054f0';
  for (const id of [P, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 54', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5468')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test5468', 'Call Air', 'CL', 'BOM')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [A, R]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const B = await one(`select public.found_airline('test5468', 'Quiet Air', 'QT', 'DEL')`);
  const RB = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };

  const v0 = Number(await one(`select (game_day + 6) / 7 + 1 from public.worlds where id = $1`, [W]));
  await as(P);
  await q(`select public.set_forecast($1, $2, array[$3::int, $4::int], 30)`, [A, R, v0 + 2, v0 + 3]);   // the airline's first flights are in week v0 + 1 or after
  await q(`select public.set_forecast($1, $2, array[$3::int], -20)`, [A, R, v0 + 4]);
  await q(`select public.set_forecast($1, $2, array[$3::int], 15)`, [A, R, v0 + 5]);
  await as(null);
  await runTo(v0 + 3);
  await as(P);
  await q(`select public.set_forecast($1, $2, array[$3::int], 0)`, [A, R, v0 + 5]);   // handed back before it flies
  await as(null);
  await runTo(v0 + 6);

  const rows = await q(`select c.*, s.earned as s_earned, s.could as s_could, s.c_fc as s_fc from public.forecast_calls c
    join public.route_week_scores s on s.route_id = c.route_id and s.week = c.week where c.world_id = $1 order by c.week`, [W]);
  ok('a row for every flown flight week with a forecast set by hand, none for a week handed back or left to autopilot',
    rows.length === 3 && rows.map((x) => x.week).join() === [v0 + 2, v0 + 3, v0 + 4].join() && rows.every((x) => x.route_id === R && x.airline_id === A)
    && rows.map((x) => x.pct).join() === '30,30,-20', JSON.stringify(rows.map((x) => [x.week, x.pct, Number(x.came_pct), x.closer])));
  const closerOf = (x) => Math.abs(Math.log((1 + Number(x.came_pct) / 100) / (1 + x.pct / 100))) < Math.abs(Math.log(1 + Number(x.came_pct) / 100));
  ok('closer is the forecast nearer to what came, on the row\'s own figures',
    rows.every((x) => x.closer === closerOf(x)), JSON.stringify(rows.map((x) => [x.week, x.pct, Number(x.came_pct), x.closer])));
  ok('what came differs from what autopilot expected (it does not know the market, and the week swings)', rows.some((x) => Math.abs(Number(x.came_pct)) > 0.05), JSON.stringify(rows.map((x) => Number(x.came_pct))));
  ok('the row carries the flight week\'s score as scored', rows.every((x) => Number(x.earned) === Number(x.s_earned) && Number(x.could) === Number(x.s_could) && Number(x.c_fc) === Number(x.s_fc)));

  const news = await q(`select game_day, body, private, airline_id from public.news where world_id = $1 and kind = 'call' order by id`, [W]);
  const first = rows[0], line = news[0]?.body ?? '';
  ok('one private line a week in the airline\'s feed, in plain words', news.length === 3 && news.every((n) => n.private === true && n.airline_id === A)
    && line.startsWith(`Mumbai – Delhi, week ${first.week}: you forecast 30% more travellers than autopilot; `)
    && line.includes(first.closer ? 'Your forecast was closer.' : 'Autopilot\'s was closer.')
    && /The week earned \d+ in every 100 it could\.$/.test(line) && news[2].body.includes('you forecast 20% fewer travellers'), line);
  ok('the line says what came against autopilot\'s forecast', new RegExp(`; (${Math.round(Math.abs(Number(first.came_pct)))}% (more|fewer) came than it expected|as many came as it expected)\\. `).test(line), line);

  // where autopilot knows every market and no week swings, exactly as many come as it expects: any hand forecast is further off
  await setp({ autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, demand_noise_sd: 0 });
  const w1 = await week();
  await as(P);
  await q(`select public.set_forecast($1, $2, array[$3::int], 10)`, [A, R, w1 + 2]);
  await as(null);
  await runTo(w1 + 3);
  const exact = (await q(`select pct, came_pct, closer from public.forecast_calls where route_id = $1 and week = $2`, [R, w1 + 2]))[0];
  const exLine = (await q(`select body from public.news where world_id = $1 and kind = 'call' order by id desc limit 1`, [W]))[0]?.body ?? '';
  ok('with the market fully known and no swing, as many came as autopilot expected and its forecast was the closer one',
    exact && exact.pct === 10 && Number(exact.came_pct) === 0 && exact.closer === false
    && exLine.includes('you forecast 10% more travellers than autopilot; as many came as it expected. Autopilot\'s was closer.'), `${JSON.stringify(exact)} ${exLine}`);

  // who reads it
  const pol = await q(`select policyname, qual from pg_policies where schemaname = 'public' and tablename = 'forecast_calls'`);
  ok('the table is read by its airline only, and written by no player', pol.length === 1 && /airline_id/.test(pol[0].qual) && /auth\.uid/.test(pol[0].qual)
    && (await one(`select has_table_privilege('authenticated', 'public.forecast_calls', 'insert') or has_table_privilege('authenticated', 'public.forecast_calls', 'update')
                     or has_function_privilege('authenticated', 'game.rm_calls(uuid, integer)', 'execute')`)) === false);

  // the chair and the consultant
  await as(P);
  const cw = await one(`select public.chair_weeks($1, $2)`, [A, R]);
  await as(P2);
  const cwb = await one(`select public.chair_weeks($1, $2)`, [B, RB]);
  await as(null);
  const nCloser = rows.filter((x) => x.closer).length;
  ok('the chair counts the route\'s own forecasts that have flown, and how many were closer', cw.calls.n === 4 && cw.calls.closer === nCloser && cwb.calls.n === 0, JSON.stringify(cw.calls));
  await setp({ consultant_open: 1 });
  await as(P);
  const st = await one(`select public.consultant_start($1)`, [A]);
  await as(null);
  const ls = await one(`select public.consultant_data($1, 'selling', '{}')`, [st.report_id]);
  const lr = ls.routes.find((x) => x.route_id === R).own_forecasts_flown;
  ok('the consultant reads the same count, and its playbook (version 7) says what to make of it', lr.n === 4 && lr.closer_than_autopilot === nCloser
    && st.playbook.includes('## 13. The player\'s own forecasts') && Number(await one(`select max(version) from public.consultant_playbook where active`)) >= 7);
  await q(`select public.consultant_finish($1, false, null, 0, 0, 0, 0, 'check')`, [st.report_id]);
  await setp({ consultant_open: 0, demand_noise_sd: 0, sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
