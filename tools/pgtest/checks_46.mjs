// The CEO's chair, its first three parts (migration 0060, spec 14.48): capacity, the score of the last four flown flight
// weeks and the gap by cause, read by an airline for its own markets only. The world has no swing, no hidden demand and
// no events.
export async function checks46(t) {
  const { db, q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('The CEO\'s chair: capacity, score and why (0060)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000046a1', P2 = '00000000-0000-0000-0000-0000000046b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = '00000000-0000-0000-0000-0000000046f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 46', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4600')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4600', 'Chair Air', 'CH', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4600', 'Rival Air', 'RV', 'BOM')`);
  const ref = async (a, b) => Number(await one(`select round(ref_fare)::int from public.markets where a = $1 and b = $2`, [a, b]));
  await as(null);
  const fdel = await ref('BOM', 'DEL'), fgoi = await ref('BOM', 'GOI');
  const acOf = async (al) => await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [al]);
  const acA = await acOf(A), acB = await acOf(B);
  await as(P1);
  const RA = await one(`select public.open_route($1, 'BOM', 'DEL', ${fdel})`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acA, RA]);
  const RG = await one(`select public.open_route($1, 'BOM', 'GOI', ${fgoi})`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acA, RG]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(P2);
  const RB = await one(`select public.open_route($1, 'BOM', 'DEL', ${fdel})`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 5)`, [B, acB, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);

  // before anything has flown: the schedule is there, the score is empty
  await as(P1);
  const c0 = await one(`select public.chair($1, $2)`, [A, RA]);
  const seatsOf = async (ac) => Number(await one(`select seats_econ + seats_biz from public.aircraft where id = $1`, [ac]));
  const sA = await seatsOf(acA), sB = await seatsOf(acB);
  ok('before a flight week has flown the chair shows the schedule and an empty score',
    c0.weeks === 0 && c0.capacity.seats_week === sA * 7 * 2 && c0.capacity.trips_week === 7 && Number(c0.score.earned) === 0 && Number(c0.score.could) === 0,
    JSON.stringify([c0.weeks, c0.capacity.seats_week, c0.capacity.trips_week, c0.score.earned]));
  ok('the share of seats counts every airline on the city pair, the rival by name',
    c0.capacity.seats_all === (sA * 7 + sB * 5) * 2 && c0.capacity.rivals.length === 1 && c0.capacity.rivals[0].name === 'Rival Air'
      && c0.capacity.rivals[0].seats === sB * 5 * 2, JSON.stringify(c0.capacity));
  await as(null);

  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };
  await run(70);   // ten weeks

  await as(P1);
  const c = await one(`select public.chair($1, $2)`, [A, RA]);
  await as(null);
  const top = await q(`select distinct s.week from public.route_week_scores s join public.routes r on r.id = s.route_id where r.airline_id = $1 order by 1 desc limit 4`, [A]);
  const wks = top.map((x) => x.week);
  const sum = async (route, sign) => (await q(`select count(*)::int as n, coalesce(sum(s.ask::float8), 0)::float8 as ask, coalesce(sum(s.earned::float8), 0)::float8 as earned,
      coalesce(sum(s.could::float8), 0)::float8 as could, coalesce(sum(s.spill::float8), 0)::float8 as spill, coalesce(sum(s.spoil::float8), 0)::float8 as spoil,
      coalesce(sum(greatest(0, s.could_free::float8 - s.could::float8)), 0)::float8 as more,
      coalesce(sum(s.c_fc::float8), 0)::float8 as fc, coalesce(sum(s.c_ps::float8), 0)::float8 as ps, coalesce(sum(s.c_rv::float8), 0)::float8 as rv, coalesce(sum(s.c_ot::float8), 0)::float8 as ot
    from public.route_week_scores s join public.routes r on r.id = s.route_id
   where r.airline_id = $1 and s.week = any($2::int[]) and (s.route_id = $3) = $4`, [A, wks, route, sign]))[0];
  const mine = await sum(RA, true), oth = await sum(RA, false);
  const near = (x, y) => Math.abs(Number(x) - Number(y)) <= 1.5;
  ok('the score is the last four flown flight weeks of this market: earned, what it could earn, spill and spoil',
    c.weeks === 4 && mine.n === 4 && c.week_to === wks[0] && c.week_from === wks[3] && near(c.score.earned, mine.earned) && near(c.score.could, mine.could)
      && near(c.score.spill, mine.spill) && near(c.score.spoil, mine.spoil) && Math.abs(c.score.ask - mine.ask) < 1e-6 * mine.ask && mine.could >= mine.earned && mine.earned > 0,
    `${c.weeks} weeks ${c.week_from} to ${c.week_to}: earned ${c.score.earned} of ${c.score.could} (${(100 * c.score.earned / c.score.could).toFixed(1)}%)`);
  const why = Number(c.why.forecast) + Number(c.why.price) + Number(c.why.rivals) + Number(c.why.ways);
  ok('the gap by cause adds up to what the market could have earned and did not',
    Math.abs(why - (mine.could - mine.earned)) <= Math.max(4, 0.002 * mine.could) && near(c.why.forecast, mine.fc) && near(c.why.ways, mine.ot),
    `causes ${why} against a gap of ${Math.round(mine.could - mine.earned)}: ${JSON.stringify(c.why)}`);
  ok('the airline\'s other markets and its whole network stand beside it',
    oth.n > 0 && near(c.score.others_earned, oth.earned) && near(c.score.others_could, oth.could)
      && Math.abs(Number(c.score.network_earned) - (mine.earned + oth.earned)) <= 3 && Math.abs(c.score.network_ask - (mine.ask + oth.ask)) < 1e-6 * (mine.ask + oth.ask),
    `others ${c.score.others_earned} of ${c.score.others_could}; network ${c.score.network_earned}`);
  const fl = (await q(`select sum(seats_e + seats_b)::float8 as seats, sum(coalesce(flown_e, 0) + coalesce(flown_b, 0))::float8 as flew, sum(spill)::float8 as turned,
      sum(bk_cx + bk_cxb)::float8 as cx from public.route_weeks where route_id = $1 and week = any($2::int[])`, [RA, wks]))[0];
  ok('capacity: the seats those weeks had, the travellers who flew and those turned away',
    Math.abs(c.capacity.seats - fl.seats) < 1e-6 && Math.abs(c.capacity.flew - fl.flew) < 1e-6 && Math.abs(c.capacity.turned_away - fl.turned) < 1e-6
      && c.capacity.flew > 0 && c.capacity.flew <= c.capacity.seats * 1.1 && Math.abs(c.capacity.connecting - fl.cx) < 1e-6,
    `${Math.round(c.capacity.flew)} flew on ${Math.round(c.capacity.seats)} seats, ${Math.round(c.capacity.turned_away)} turned away`);
  ok('what seats to spare would have brought is kept apart from the score', near(c.capacity.more_seats, mine.more) && Number(c.capacity.more_seats) >= 0,
    `${c.capacity.more_seats}`);
  ok('the chair leaves out the workings: no seat worth, no travellers at each fare',
    !/seat_e|seat_b|q_could|q_free|best_path|pax_cost/.test(JSON.stringify(c)), Object.keys(c).join(','));

  // who may sit in it
  await as(P2);
  await t.fails('another airline\'s chair is refused', `select public.chair('${A}', '${RA}')`, /Not your airline/);
  await t.fails('and a route that is not the airline\'s own', `select public.chair('${B}', '${RA}')`, /Not your route/);
  const cb = await one(`select public.chair($1, $2)`, [B, RB]);
  ok('the rival sees its own market, with the first airline as its rival', cb.weeks === 4 && cb.capacity.rivals[0].name === 'Chair Air'
    && cb.capacity.seats_week === sB * 5 * 2, JSON.stringify([cb.weeks, cb.capacity.rivals]));
  // an airline with no owner (a computer-run one): the owner check compares with nothing, and must still refuse
  await as(null);
  await q(`update public.airlines set user_id = null, is_ai = true where id = $1`, [B]);
  await as(P1);
  await t.fails('a computer-run airline\'s chair is refused to a player', `select public.chair('${B}', '${RB}')`, /Not your airline/);
  await t.fails('and its view of the markets (0059\'s check let this through)', `select public.markets_seen('${B}', array['BOM'])`, /Not your airline/);
  await as(null);
  const srv = await one(`select public.chair($1, $2) ->> 'weeks'`, [B, RB]);
  ok('the server may still read any airline\'s', Number(srv) === 4, srv);
  await q(`update public.airlines set user_id = $2, is_ai = false where id = $1`, [B, P2]);
  await as(null);
  const pol = await q(`select policyname, qual from pg_policies where schemaname = 'public' and tablename = 'route_week_scores'`);
  ok('the score table itself stays for admins only', pol.length === 1 && /is_admin/.test(pol[0].qual), JSON.stringify(pol.map((x) => x.policyname)));
  const calls = Number(await one(`select (length(prosrc) - length(replace(prosrc, 'perform game.history_call()', ''))) / length('perform game.history_call()')
    from pg_proc where oid = 'game.tick()'::regprocedure`));
  ok('the scheduler asks for old detail to move to files once an hour, not twice (0055 had the line twice)', calls === 1, `${calls}`);
  const fn = (await q(`select p.provolatile, p.prosecdef from pg_proc p where p.oid = 'public.chair(uuid,uuid)'::regprocedure`))[0];
  ok('the chair only reads', fn.provolatile === 's' && fn.prosecdef === true, JSON.stringify(fn));
}
