// Connections sell again on city pairs nobody flies nonstop (migration 0070, spec 14.58).
export async function checks56(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('Connections where nobody flies direct (0070)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, ptest_auto: 0 });
  const P = '00000000-0000-0000-0000-0000000056a1', P2 = '00000000-0000-0000-0000-0000000056b1', W = '00000000-0000-0000-0000-0000000056f0';
  for (const id of [P, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 56', 0.15, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test5670')`, [W]);
  // A flies Hyderabad to Guwahati and to Kochi, thin enough to fly with seats to spare. Nobody flies Kochi to Guwahati: only A's connection through Hyderabad joins them.
  await as(P);
  const A = await one(`select public.found_airline('test5670', 'Hub Air', 'HB', 'HYD')`);
  const R = await one(`select public.open_route($1, 'HYD', 'GAU')`, [A]);
  const RP = await one(`select public.open_route($1, 'HYD', 'COK')`, [A]);
  const acs = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [A])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[0], R]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, acs[1] ?? acs[0], RP]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };
  const cx = async (r, w0, w1) => (await q(`select 2 * coalesce(sum(coalesce(bk_cx, 0)), 0) as n, 2 * coalesce(sum(coalesce(rev_cx, 0)), 0) as rev,
    2 * coalesce(sum(rev_e + rev_b), 0) as money from public.route_weeks where route_id = $1 and week between $2 and $3`, [r, w0, w1]))[0];
  await runTo(4);
  const w = await week();
  const off = await cx(R, 1, 60);
  ok('nonstop only: no connecting travellers', Number(off.n) === 0, JSON.stringify(off));

  // ---------- both routes sell connections: the pair nobody flies direct gets its travellers ----------
  await as(P);
  await q(`select public.set_network($1, $2, true)`, [A, RP]);
  const qt = await one(`select public.connection_quote($1, $2)`, [A, R]);
  const o = Object.fromEntries((qt.options ?? []).map((x) => [x.key, x]));
  ok('the quote now counts the city pair nobody flies direct: every setting but Nonstop only carries connecting travellers',
    qt.options?.length === 4 && Number(o.nonstop.connecting) === 0 && Number(o.locals.connecting) > 0
    && Number(o.balanced.connecting) >= Number(o.locals.connecting) && Number(o.feed.connecting) >= Number(o.balanced.connecting),
    qt.options?.map((x) => `${x.key} ${x.connecting}`).join(' | ') ?? JSON.stringify(qt));
  await q(`select public.set_network($1, $2, true)`, [A, R]);   // Balanced
  await as(null);
  await runTo(w + 5);
  const on = await cx(R, w + 1, w + 4), onP = await cx(RP, w + 1, w + 4);
  const rel = (a, b) => Math.abs(Number(a) - Number(b)) / Math.max(1, Math.abs(Number(b)));
  ok('the engine carries them, on both routes alike, and they bring money', Number(on.n) > 5 && Math.abs(Number(on.n) - Number(onP.n)) < 0.01 && Number(on.rev) > 0 && Number(onP.rev) > 0,
    `${Math.round(on.n)} connecting travellers in four weeks, ${Math.round(on.rev)} on this route, ${Math.round(onP.rev)} on the other`);
  ok('about as many as the quote said for that setting, and about the money', rel(o.balanced.connecting, on.n) < 0.25 && rel(o.balanced.route, on.money) < 0.1,
    `connecting ${o.balanced.connecting} quoted, ${Math.round(on.n)} carried; money ${o.balanced.route} quoted, ${Math.round(on.money)} earned`);
  // 0071: a year ahead, as every market; and the fare is the routes' setting of the pair's own fare
  const now = await week();
  const far = await cx(R, now + 20, now + 45);
  ok('a pair nobody flies direct is sold by connection as far ahead as its routes (0071)', Number(far.n) > 0
    && (await one(`select count(*)::int from public.game_params where key = 'conn_only_weeks'`)) === 0, `${Number(far.n).toFixed(1)} on weeks ${now + 20} to ${now + 45}`);
  const pairFare = Number(await one(`select m.ref_fare * coalesce(w.fare_index, 1) from public.markets m, public.worlds w where m.a = 'COK' and m.b = 'GAU' and w.id = $1`, [W]));
  const paid = (Number(on.rev) + Number(onP.rev)) / Number(on.n);
  ok('a connecting traveller pays the setting (Balanced, 80%) of the pair\'s own fare, shared between the two routes (0071)',
    rel(paid, 0.8 * pairFare) < 0.02, `${Math.round(paid)} paid, 80% of ${Math.round(pairFare)} is ${Math.round(0.8 * pairFare)}`);
  ok('the way round may be 1.7 times direct at most (0071)', Number(await one(`select num from public.game_params where key = 'conn_calc_detour'`)) === 1.7);

  // ---------- once somebody flies the pair nonstop, the connection has a rival ----------
  await as(P2);
  const B = await one(`select public.found_airline('test5670', 'Straight Air', 'SG', 'COK')`);
  const RB = await one(`select public.open_route($1, 'COK', 'GAU')`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 14)`, [B, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  const w2 = await week();
  const firstB = Number(await one(`select game.week_of(greatest(r.first_flight_day, al.first_flight_day)) from public.routes r join public.airlines al on al.id = r.airline_id where r.id = $1`, [RB]));
  // connecting travellers booked in ONE week of selling for five flight weeks inside the window, before and after the nonstop is on sale there
  const sold = async (wk0) => Number(await one(`select 2 * coalesce(sum(coalesce(bk_cx, 0)), 0) from public.route_weeks where route_id = $1 and week between $2 and $3`, [R, wk0, wk0 + 4]));
  const t0 = firstB + 2, b0 = await sold(t0);
  await runTo(w2 + 1); const b1 = await sold(t0);
  await runTo(Math.max(firstB, w2 + 2)); const b2 = await sold(t0);
  const mA = Number((await cx(R, t0, t0 + 4)).rev) + Number((await cx(RP, t0, t0 + 4)).rev);
  await runTo(Math.max(firstB, w2 + 2) + 1); const b3 = await sold(t0);
  const mB = Number((await cx(R, t0, t0 + 4)).rev) + Number((await cx(RP, t0, t0 + 4)).rev);
  const nsFare = (await q(`select min(price_e) as lo, max(price_e) as hi from public.route_weeks where route_id = $1 and week between $2 and $3`, [RB, t0, t0 + 4]))[0];
  const m0 = Number((await cx(R, t0, t0 + 4)).rev) + Number((await cx(RP, t0, t0 + 4)).rev);
  const nonstopOn = Number(await one(`select count(*) from public.route_weeks where route_id = $1 and week between $2 and $3`, [RB, t0, t0 + 4]));
  ok('with a nonstop on the pair the connection still sells, but to fewer travellers a week', nonstopOn > 0 && b1 - b0 > 0 && b3 - b2 > 0 && b3 - b2 < b1 - b0,
    `a week's connecting bookings for weeks ${t0} to ${t0 + 4}: ${(b1 - b0).toFixed(1)} before the nonstop, ${(b3 - b2).toFixed(1)} with it`);
  const paid2 = (mB - mA) / Math.max(1e-9, b3 - b2);
  ok('and it then sells under the nonstop\'s fare, not under the reference fare (0071)', paid2 < Number(nsFare.hi) && paid2 > 0.6 * Number(nsFare.lo) && Math.abs(m0) >= 0,
    `${Math.round(paid2)} a connecting traveller that week; the nonstop's Saver fare ${nsFare.lo} to ${nsFare.hi}`);

  // ---------- the previews that sell no connections still run ----------
  await as(P);
  const pv = await one(`select public.rm_preview($1, $2, null, $3)`, [A, R, JSON.stringify([{ policy: 'fill' }, { policy: 'top' }])]).catch((e) => ({ error: e.message }));
  await as(null);
  ok('the preview that sells no connections still runs beside such markets', !pv?.error, JSON.stringify(pv).slice(0, 200));

  const pb = (await q(`select version, body from public.consultant_playbook where active order by version desc limit 1`))[0];
  ok('playbook version 9 tells the consultant', pb.version >= 9 && pb.body.includes('## 15. Connections where nobody flies direct'), `version ${pb.version}`);
  ok('the register still misses nothing', (await one(`select count(*)::int from game.register_gaps()`)) === 0);

  await setp({ sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
