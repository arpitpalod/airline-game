// A computer-run airline short of cash stays out of new markets, and its world's day still runs (migration 0044).
// Found by the season simulation on 1 Dec 2026: the launch fee was refused to an airline in the red and stopped run_day.
export async function checks30(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('A computer-run airline short of cash stays out of new markets (0044)');
  const W = await one(`with w as (insert into public.worlds (name, demand_scale) values ('Test 30', 0.5) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3000' from w returning world_id`);
  const run = async (n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const botsOnPair = () => one(`select count(*)::int from public.routes r join public.airlines a on a.id = r.airline_id
    where r.world_id = $1 and a.is_ai and r.status = 'open' and least(r.origin, r.dest) = 'DEL' and greatest(r.origin, r.dest) = 'PAT'`, [W]);
  const P = await one(`select public.found_airline('test3000', 'Patna Flyer', 'PF', 'DEL')`);
  await q(`select public.admin_start_world($1)`, [W]);
  const ref = Number(await one(`select ref_fare from public.markets where a = 'DEL' and b = 'PAT'`));
  const R = await one(`select public.open_route($1, 'DEL', 'PAT', $2)`, [P, ref]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1), $2, 7)`, [P, R]);
  // the player's Delhi–Patna looks full at the reference fare over the 28 days before each quarter, so it draws them in
  const looksFull = () => q(`update public.route_daily set pax_econ = seats_econ, pax_biz = seats_biz where route_id = $1;
    update public.routes set fare_econ = $2 where id = $1`, [R, ref]);
  const toQuarterEve = async () => { const d = await day(); await run(91 * Math.ceil((d + 1) / 91) - 1 - d); };
  await toQuarterEve();
  if ((await day()) < 120) { await run(1); await toQuarterEve(); }   // past the pre-launch, so the route has flown
  await looksFull();
  await q(`update public.airline_finance f set cash_inr = -765000000 from public.airlines a
            where a.id = f.airline_id and a.world_id = $1 and a.is_ai`, [W]);
  let err = null;
  try { await run(1); } catch (e) { err = e.message; }
  ok('a quarter with every computer-run airline in the red still runs', err === null, err ?? `day ${await day()}`);
  ok('and none of them enters the player market', (await botsOnPair()) === 0);
  // with cash again, the next quarter one of them does: the same market draws them in
  await q(`update public.airline_finance f set cash_inr = 5000000000 from public.airlines a
            where a.id = f.airline_id and a.world_id = $1 and a.is_ai`, [W]);
  await toQuarterEve();
  await looksFull();
  await run(1);
  ok('with cash again, one enters at the next quarter', (await botsOnPair()) === 1, `day ${await day()}`);
}
