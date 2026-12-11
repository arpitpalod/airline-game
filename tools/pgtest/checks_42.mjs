// The score (migration 0056, spec 14.44): for every route and flown flight week, what it earned of what it could have
// earned with full knowledge and the same seats, the gap as seats flown empty and seats sold too cheaply, and what the
// market would have paid with seats to spare. The world here has no swing, no hidden demand and no events, so the
// engine knows everything the yardstick knows and must score close to it.
export async function checks42(t) {
  const { q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('The score (0056)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000042a1', P2 = '00000000-0000-0000-0000-0000000042b1', ADMIN = '00000000-0000-0000-0000-0000000042c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 42', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ('Test 42', 0.5, 25, false, 0, true, 'v2', 0) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test4200' from w returning world_id`);
  await as(P1);
  const A = await one(`select public.found_airline('test4200', 'Score Air', 'SC', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4200', 'Other Air', 'OT', 'DEL')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  // a thin market out of Mumbai: one daily flight has seats to spare there
  const thin = (await q(`select case when m.a = 'BOM' then m.b else m.a end as far, round(m.ref_fare)::int as ref from public.markets m
    where 'BOM' in (m.a, m.b) and m.zone = 'india' and m.km between 400 and 1500 and (m.n_biz + m.n_lei + m.n_bud) between 150 and 260
    order by (m.n_biz + m.n_lei + m.n_bud) limit 1`))[0];
  await as(P1);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);          // tight: a huge market, one aircraft, a rival
  const ac = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, R]);
  const RT = await one(`select public.open_route($1, 'BOM', $2, ${thin.ref})`, [A, thin.far]);   // thin: alone, seats to spare
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, ac, RT]);
  await as(P2);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };
  const near = (a, b, rel = 1e-3) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));
  await run(8);   // two weeks of selling
  // a fare ceiling far too low on the tight route for flight week 8, and a flight week whose running sums start late
  await as(P1);
  // 0067: no player function sets a fare ceiling any more; the engine still reads one, so the check writes it
  await q(`insert into public.route_week_plans (route_id, week, fare_max, set_day) values ($1, 8, $2, 0)`, [R, Math.round(ref * 0.6)]);
  await as(null);
  await run(22);  // four weeks of selling
  await q(`delete from game.route_week_oracle where route_id = $1 and week = 9`, [R]);   // as a flight week on sale before the score existed
  const now4 = Number(await one(`select game.week_of($1)`, [await day()]));

  // ---------- the running sums ----------
  const o = (await q(`select (select count(*) from game.route_week_oracle x join public.routes r on r.id = x.route_id where r.world_id = $1) as n,
      (select count(*) from public.route_weeks x where x.world_id = $1 and x.week > $2 and x.seats_e > 0) as on_sale,
      (select count(*) from game.route_week_oracle x join public.routes r on r.id = x.route_id where r.world_id = $1 and x.week <= $2) as stale,
      (select bool_and(array_length(x.qe, 1) = 10 and array_length(x.re, 1) = 10
              and x.qe[1] >= x.qe[2] and x.qe[2] >= x.qe[5] and x.qe[5] >= x.qe[10] and x.re[1] >= x.re[5] and x.re[5] >= x.re[10] and x.qe[1] > 0)
         from game.route_week_oracle x join public.routes r on r.id = x.route_id where r.world_id = $1) as shape`, [W, now4]))[0];
  ok('every flight week on sale has its running sums, and a flown one none', Number(o.n) === Number(o.on_sale) - 1 && Number(o.stale) === 0, `${o.n} of ${o.on_sale} on sale (one removed by this check)`);
  ok('a dearer seat means fewer travellers and less money, for each of the ten seat worths', o.shape === true);

  await run(64);  // ten weeks of selling: flight weeks 3 to 10 flown
  const rows = await q(`select r.id, s.*, (s.earned / nullif(s.could, 0))::float8 as share from public.route_week_scores s
    join public.routes r on r.id = s.route_id where r.world_id = $1 order by r.id, s.week`, [W]);
  const of = (route, week) => rows.find((x) => x.id === route && x.week === week);
  const flown = Number(await one(`select count(*) from public.route_weeks where world_id = $1 and flown_e is not null`, [W]));
  ok('each flown flight week is scored once', rows.length === flown && flown >= 20 && new Set(rows.map((x) => x.id + ':' + x.week)).size === rows.length, `${rows.length} scores for ${flown} flown flight weeks`);

  // ---------- the sums tie up ----------
  const tot = await q(`select route_id, week, (rev_e + rev_b)::float8 as rev, (bk_be + bk_l + bk_u - coalesce(bk_cx, 0))::float8 as q from public.route_weeks where world_id = $1 and flown_e is not null`, [W]);
  const whole = rows.filter((x) => x.whole);
  ok('earned is the money the flight week took, and the travellers it carried', whole.length >= 20 && whole.every((x) => {
    const w = tot.find((y) => y.route_id === x.id && y.week === x.week); return near(x.earned, w.rev) && near(x.q_e, w.q); }));
  ok('what it could earn is never less than it earned, nor more than with seats to spare; the gap is empty seats plus seats sold too cheaply',
    rows.every((x) => x.could >= x.earned * (1 - 1e-6) && x.could_free >= x.could * (1 - 1e-6) && x.spoil >= 0 && x.spill >= -1
      && near(x.spoil + x.spill, x.could - x.earned, 1e-3) && x.q_could_e <= x.cap_e + 0.5 && x.q_free_e >= x.q_could_e - 0.5
      && x.best_path <= x.could * (1 + 1e-6) && x.pax_cost > 0));

  // ---------- with seats to spare the engine and the yardstick agree ----------
  const th = rows.filter((x) => x.id === RT);
  ok('alone with seats to spare: the engine earns what the yardstick says, a seat is worth nothing, nothing is sold too cheaply',
    th.length >= 7 && th.every((x) => x.share > 0.99 && x.share <= 1 && x.seat_e === 0 && x.q_free_e < x.cap_e && near(x.could, x.could_free) && x.spill < 0.002 * x.could),
    `share ${Math.min(...th.map((x) => x.share)).toFixed(4)} to ${Math.max(...th.map((x) => x.share)).toFixed(4)}; ${Math.round(th[0].q_e)} carried in ${Math.round(th[0].cap_e)} seats`);

  // ---------- short of seats: a seat has a worth, and the gap is seats sold too cheaply ----------
  const ti = rows.filter((x) => x.id === R && x.week !== 8 && x.whole);
  ok('short of seats: a seat is worth more than the reference fare, every seat is filled on the best path, and the engine comes close',
    ti.length >= 5 && ti.every((x) => x.share > 0.9 && x.share <= 1 && x.seat_e > ref && near(x.q_could_e, x.cap_e, 1e-3) && x.q_free_e > 5 * x.cap_e
      && x.could_free > 3 * x.could && x.spoil < 0.01 * x.could),
    `share ${Math.min(...ti.map((x) => x.share)).toFixed(3)} to ${Math.max(...ti.map((x) => x.share)).toFixed(3)}; a seat worth ${Math.round(ti[0].seat_e)} against a reference fare of ${ref}`);
  const rv = rows.filter((x) => x.id === R2 && x.whole);
  ok('the rival on the same market is scored against the same yardstick, with this airline held as it was', rv.length >= 5 && rv.every((x) => x.share <= 1 && x.seat_e > ref) && rv.filter((x) => x.week !== 8).every((x) => x.share > 0.9),
    `share ${Math.min(...rv.filter((x) => x.week !== 8).map((x) => x.share)).toFixed(3)} to ${Math.max(...rv.map((x) => x.share)).toFixed(3)}`);
  const rv8 = rv.find((x) => x.week === 8);
  ok('and the week this airline dumped its fares is the rival\'s worst: it was not ready for them', rv8 && rv8.share < Math.min(...rv.filter((x) => x.week !== 8).map((x) => x.share)),
    `week 8: ${(rv8.share * 100).toFixed(0)}%`);

  // ---------- a bad setting shows ----------
  const bad = of(R, 8), good = of(R, 7);
  ok('a fare ceiling set far too low costs that flight week a quarter of what it could earn, as seats sold too cheaply',
    bad && good && bad.share < good.share - 0.2 && bad.share < 0.75 && bad.spill > 0.2 * bad.could && near(bad.could, good.could, 0.1),
    `week 8 earned ${(bad.share * 100).toFixed(0)}% of what it could, week 7 ${(good.share * 100).toFixed(0)}%`);

  // ---------- a flight week already on sale when scoring began ----------
  const late = of(R, 9);
  const since = (await q(`select sum(h.rev_e + h.rev_b)::float8 as rev, sum(h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as q from public.route_week_history h
    where h.route_id = $1 and h.week = 9 and h.sell_week >= $2`, [R, late.from_week]))[0];
  const all9 = tot.find((y) => y.route_id === R && y.week === 9);
  ok('it is scored from then on: only the money and seats of those weeks, and marked as not the whole sale', late.whole === false && late.from_week === now4 + 1
    && near(late.earned, since.rev, 2e-3) && late.earned < all9.rev && near(late.q_e, since.q, 2e-3) && late.cap_e < of(R, 10).cap_e && late.share > 0.85 && late.share <= 1,
    `from week ${late.from_week}: earned ${Math.round(late.earned)} of the flight week's ${Math.round(all9.rev)}, in ${Math.round(late.cap_e)} seats left`);

  // ---------- picking the seat worth ----------
  const pick = async (qs, rs, cap) => (await q(`select * from game.oracle_pick($1::float8[], $2::float8[], game.oracle_grid(), $3)`, [qs, rs, cap]))[0];
  const Q = [100, 90, 80, 70, 60, 50, 40, 30, 20, 10], RR = [1000, 990, 960, 910, 840, 750, 640, 510, 360, 190];
  const p1 = await pick(Q, RR, 150), p2 = await pick(Q, RR, 85), p3 = await pick(Q, RR, 5), p4 = await pick([0, 0, 0, 0, 0, 0, 0, 0, 0, 0], RR, 50);
  ok('seats to spare: the free path; between two worths: in proportion; dearer than the grid: scaled; no travellers: nothing',
    p1.q === 100 && p1.r === 1000 && p1.w === 0 && p2.q === 85 && near(p2.r, 975) && near(p2.w, 0.15) && p3.q === 5 && near(p3.r, 95) && near(p3.w, 2.1) && p4.q === 0 && p4.r === 0,
    JSON.stringify([p1, p2, p3]));

  // ---------- who may read; what the engine was given ----------
  const pol = await q(`select policyname, cmd, qual from pg_policies where schemaname = 'public' and tablename = 'route_week_scores'`);
  const grants = await q(`select grantee, privilege_type from information_schema.role_table_grants
    where table_name in ('route_week_scores', 'route_week_oracle') and grantee in ('anon', 'authenticated') order by 1, 2`);
  ok('admins read the scores for now, nobody writes them from the app, and the running sums are out of reach', pol.length === 1 && pol[0].cmd === 'SELECT' && /is_admin/.test(pol[0].qual)
    && grants.length === 1 && grants[0].grantee === 'authenticated' && grants[0].privilege_type === 'SELECT', JSON.stringify(grants));
  const src = await one(`select prosrc from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'game' and p.proname = 'rm_sell'`);
  ok('the selling week asks before each step\'s bookings and scores at its end', (src.match(/perform game\.rm_oracle\((0|t)\)/g) || []).length === 2
    && /rm_history\(p_world, p_day\);[^\n]*\n\s*perform game\.rm_score\(p_world, p_day\)/.test(src));

  // ---------- the data bank ----------
  await as(ADMIN);
  const d7 = await one(`select public.data_bank($1, 'BOM', 'DEL', 7)`, [W]);
  const dn = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, 30]);
  await as(null);
  const s7 = d7.airlines.find((x) => x.code === 'SC').score;
  ok('the data bank shows a flown week\'s score for each airline, and none for a week still on sale', s7 && near(s7.earned, good.earned, 1e-6) && near(s7.could, good.could, 1e-6)
    && near(s7.share, good.share, 2e-3) && near(s7.spill, good.spill, 1e-5) && near(s7.more_seats, good.could_free - good.could, 1e-5) && s7.whole === true
    && s7.rask > 0 && s7.rask_could >= s7.rask && d7.airlines.find((x) => x.code === 'OT').score.share > 0.9 && dn.airlines.every((x) => x.score === null), JSON.stringify(s7));

  // ---------- the first engine keeps none ----------
  const v1 = await one(`select count(*) from public.route_week_scores s join public.routes r on r.id = s.route_id join public.worlds w on w.id = r.world_id where w.rm <> 'v2'`);
  ok('worlds on the first engine are not scored (the older checks are unchanged)', Number(v1) === 0);
}
