// A computer-run airline short of cash stays out of new markets, and its world's day still runs (migration 0044).
// Found by the season simulation on 1 Dec 2026: the launch fee was refused to an airline in the red and stopped run_day.
// Two worlds alike: in one every computer-run airline is in the red at the quarter, the other is the control.
export async function checks30(t) {
  const { q, one, ok, fails, as } = t;
  await as(null);
  console.log('A computer-run airline short of cash stays out of new markets (0044)');
  // the checks around this one run with the old prices (no launch fee: run.mjs); the stop needs the fee of 0033
  const fee0 = await one(`select num from public.game_params where key = 'route_launch_inr'`);
  await q(`update public.game_params set num = 2500000 where key = 'route_launch_inr'`);
  const setup = async (name, code) => {
    const W = await one(`with w as (insert into public.worlds (name, demand_scale) values ($1, 0.5) returning id)
      insert into public.world_secrets (world_id, invite_code) select id, $2 from w returning world_id`, [name, code]);
    const P = await one(`select public.found_airline($1, 'Patna Flyer', 'PF', 'DEL')`, [code]);
    await q(`select public.admin_start_world($1)`, [W]);
    const ref = Number(await one(`select ref_fare from public.markets where a = 'DEL' and b = 'PAT'`));
    const R = await one(`select public.open_route($1, 'DEL', 'PAT', $2)`, [P, ref]);
    await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1), $2, 7)`, [P, R]);
    return { W, R, ref };
  };
  const run = async (W, n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const day = async (W) => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const botsOnPair = (W) => one(`select count(*)::int from public.routes r join public.airlines a on a.id = r.airline_id
    where r.world_id = $1 and a.is_ai and r.status = 'open' and least(r.origin, r.dest) = 'DEL' and greatest(r.origin, r.dest) = 'PAT'`, [W]);
  // the player's Delhi–Patna looks full at the reference fare over the 28 days before the quarter, so it draws them in
  const looksFull = async ({ R, ref }) => {
    await q(`update public.route_daily set pax_econ = seats_econ, pax_biz = seats_biz where route_id = $1`, [R]);
    await q(`update public.routes set fare_econ = $2 where id = $1`, [R, ref]);
  };
  const A = await setup('Test 30 red', 'test30aa'), B = await setup('Test 30 control', 'test30bb');
  for (const x of [A, B]) {
    const d = await day(x.W); const eve = 91 * Math.ceil((d + 1) / 91) - 1;
    await run(x.W, eve - d);   // to the eve of the first quarter (these checks run without a pre-launch)
    await looksFull(x);
  }
  await q(`update public.airline_finance f set cash_inr = -765000000 from public.airlines a
            where a.id = f.airline_id and a.world_id = $1 and a.is_ai`, [A.W]);
  let err = null;
  try { await run(A.W, 1); } catch (e) { err = e.message; }
  await run(B.W, 1);
  ok('a quarter with every computer-run airline in the red still runs', err === null, err ?? `day ${await day(A.W)}`);
  ok('and none of them enters the player market', (await botsOnPair(A.W)) === 0);
  await fails('the launch fee it used to try is refused to an airline in the red (the old cause of the stop)',
    `select public.open_route((select id from public.airlines where world_id = '${A.W}' and code = 'KOL'), 'DEL', 'PAT', ${A.ref})`, /Not enough cash/);
  ok('in the same world with cash, one enters that quarter', (await botsOnPair(B.W)) === 1, `day ${await day(B.W)}`);
  await q(`update public.game_params set num = $1 where key = 'route_launch_inr'`, [fee0]);
}
