// ASK and RPK in the quarterly reports; the consultant reads the airline measures (migration 0049, spec 15).
export async function checks35(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('ASK and RPK in the quarterly reports, the airline measures for the consultant (0049)');
  const A = await one(`select al.id from public.airlines al join public.worlds w on w.id = al.world_id where w.name = 'Test 33' and not al.is_ai`);
  const W = await one(`select world_id from public.airlines where id = $1`, [A]);
  while (Number(await one(`select game_day from public.worlds where id = $1`, [W])) < 183) await q(`select game.run_day($1)`, [W]);
  // quarter 2 covers days 92 to 182, as the backfill maps them: (day + 90) / 91
  const rows = await q(`select q.airline_id, q.ask::float as ask, q.rpk::float as rpk,
      (select sum(d.ask) from public.airline_daily d where d.airline_id = q.airline_id and d.game_day between 92 and 182)::float as ask_days,
      (select sum(d.ask) from public.airline_daily d where d.airline_id = q.airline_id and (d.game_day + 90) / 91 = 2)::float as ask_map,
      (select sum(d.rpk) from public.airline_daily d where d.airline_id = q.airline_id and d.game_day between 92 and 182)::float as rpk_days
    from public.quarterly_reports q join public.airlines al on al.id = q.airline_id where al.world_id = $1 and q.quarter = 2`, [W]);
  ok('every airline\'s quarter carries its ASK and RPK, the sums of its days', rows.length > 1 && rows.every((r) => r.ask > 0 && Math.abs(r.ask - r.ask_days) < 1 && Math.abs(r.rpk - r.rpk_days) < 1),
    `${rows.length} airlines; ours ${rows.find((r) => r.airline_id === A)?.ask}`);
  ok('the backfill\'s quarter of a day matches the engine\'s', rows.every((r) => Math.abs(r.ask_map - r.ask_days) < 1));
  const rep = await one(`insert into public.consultant_reports (airline_id, world_id, game_day, fee_inr) values ($1, $2, 183, 0) returning id`, [A, W]);
  const ov = await one(`select public.consultant_data($1, 'overview')`, [rep]);
  const m = ov.last_28_days;
  ok('the consultant reads ASK, RPK, RASK, CASK, CASK ex-fuel and yield', m && m.ask > 0 && m.rpk > 0 && m.rask > 0 && m.cask > m.cask_ex_fuel && m.yield > 0
    && Math.abs(m.rpk / m.ask - m.load_factor) < 0.002, m ? `RASK ${m.rask} CASK ${m.cask} ex-fuel ${m.cask_ex_fuel} yield ${m.yield}` : 'none');
  const rts = await one(`select public.consultant_data($1, 'routes')`, [rep]);
  ok('the routes look-up gives each route its load (passengers over seats), not 0', rts.length > 0 && rts.every((r) => r.seats_28d > 0
    && Math.abs(r.load_factor_28d - r.passengers_28d / r.seats_28d) < 0.0006 && r.load_factor_28d > 0), rts.map((r) => r.load_factor_28d).join(' '));
  const vs = ov.cost_per_seat_km_vs_industry ?? {};
  // a wet-leased aircraft's crew and maintenance are in its rent (the lessor pays them), so those lines can be 0
  ok('costs against the industry carry the airline\'s own figure beside the median', Object.keys(vs).length === 7
    && Object.values(vs).every((x) => x.yours != null && x.yours >= 0 && x.industry_median > 0) && vs.fuel.yours > 0
    && Math.abs(Object.values(vs).reduce((s, x) => s + x.yours, 0) - m.cask) < 0.3 * m.cask,
    Object.entries(vs).map(([k, x]) => `${k} ${x.yours}/${x.industry_median}`).join(', '));
  ok('a lasting change shows no end week', (ov.shocks_now ?? []).every((x) => x.until_week === null || x.until_week >= 2), JSON.stringify(ov.shocks_now ?? []).slice(0, 120));
  ok('flights come as whole numbers', Number.isInteger(m.flights));
  const rw = await one(`select public.consultant_data($1, 'route_weeks', jsonb_build_object('route_id', $2::text))`, [rep, rts[0].route_id]);
  ok('route weeks count the overbooked apart from travellers on cut flights', Array.isArray(rw) && rw.every((x) => 'on_cancelled_flights' in x && 'denied_boarding' in x));
  ok('and ASK and RPK by quarter', (ov.quarters ?? []).some((x) => x.quarter === 2 && x.ask > 0 && x.rpk > 0));
  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('the playbook names the measures and the delay rules (version 3; rewritten as version 4 by 0065)', pb.version >= 3 && pb.body.includes('The airline measures') && pb.body.includes('Delays and brand'),
    `version ${pb.version}`);
  await q(`delete from public.consultant_reports where id = $1`, [rep]);
}
