// No airline gets a rule others don't: a computer-run airline's starting network fits the seats between countries too
// (migration 0046, spec 14.37).
export async function checks32(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('Computer-run airlines start within the seats between countries (0046)');
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling)
    values ('Test 32', 0.5, 25, false, 13, true) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3200' from w returning world_id`);
  // seat limits a tenth of Real: tighter than the computer-run airlines' starting flights to the UAE
  await q(`insert into public.world_params (world_id, key, num, public) values ($1, 'seat_limit_mult', 0.1, true)`, [W]);
  await q(`select public.found_airline('test3200', 'Quota Air', 'QQ', 'DEL')`);
  await q(`select public.admin_start_world($1)`, [W]);
  const rows = await q(`select sl.country, game.seat_limit($1, sl.country) as lim,
      (select coalesce(sum(game.seats_used($1, sl.country, a.id)), 0) from public.airlines a where a.world_id = $1 and a.is_ai) as bots
    from public.seat_limits sl`, [W]);
  const over = rows.filter((r) => Number(r.bots) > Number(r.lim));
  const ae = rows.find((r) => r.country === 'AE');
  ok('every country: the computer-run airlines start within the free seats', over.length === 0, JSON.stringify(over));
  ok('and they still fly to the UAE, up to the limit', Number(ae.bots) > 0 && Number(ae.bots) <= Number(ae.lim), `${ae.bots} of ${ae.lim}`);
  // and after two quarter ends, where they rebalance their schedules and may enter markets
  while (Number(await one(`select game_day from public.worlds where id = $1`, [W])) < 185) await q(`select game.run_day($1)`, [W]);
  const later = await q(`select sl.country, game.seat_limit($1, sl.country) as lim,
      (select coalesce(sum(game.seats_used($1, sl.country, a.id)), 0) from public.airlines a where a.world_id = $1 and a.is_ai) as bots
    from public.seat_limits sl`, [W]);
  ok('still within them after two quarter ends', later.every((r) => Number(r.bots) <= Number(r.lim)),
    JSON.stringify(later.filter((r) => Number(r.bots) > 0)));
}
