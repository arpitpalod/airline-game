// The smoothed brand target starts at the airline's brand, not at one day's target (migration 0048, spec 14.38).
export async function checks34(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('The brand target starts at the brand (0048)');
  const A = await one(`select d.airline_id from public.airline_daily d join public.airlines al on al.id = d.airline_id
    join public.worlds w on w.id = al.world_id where w.name = 'Test 33' order by d.game_day desc limit 1`);
  const W = await one(`select world_id from public.airlines where id = $1`, [A]);
  const tsm = Number(await one(`select num from public.game_params where key = 'brand_target_smooth'`));
  await q(`update public.airlines set brand = 60, brand_target = null where id = $1`, [A]);
  await q('begin');
  await q(`update public.game_params set num = 1.2 where key = 'brand_otp_ref'`);   // a bad first day: the day's target far lower
  await q(`select game.run_day($1)`, [W]);
  const r = (await q(`select brand::float, brand_day::float, brand_target::float from public.airlines where id = $1`, [A]))[0];
  await q('rollback');
  ok('a first day starts the target at the brand and moves it a tenth of the way to the day\'s target',
    r.brand_day < 50 && Math.abs(r.brand_target - (60 + tsm * (r.brand_day - 60))) < 1e-6 && r.brand > 58,
    `day's target ${r.brand_day.toFixed(1)}, target 60 -> ${r.brand_target.toFixed(1)}, brand 60 -> ${r.brand}`);
}
