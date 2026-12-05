// Autopilot prices from what it has learned (migration 0057, spec 14.45): each city pair's own price sensitivity (the
// truth), autopilot's forecast and price estimate against it, rivals seen late, what a flown week teaches, the gap by
// cause in the score, and the one admin value. The world has no swing, no hidden demand and no events, and a fixed id,
// so every market's own price sensitivity here is the same on every run.
export async function checks43(t) {
  const { db, q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('Autopilot learns (0057)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const SIZES = { ap_skill_top: 0.93, ap_skill_ref: 0.84, ap_fc_week_sd: 0.4, ap_prior_sd: 0.45, ap_obs_sd: 0.3, ap_ps_weeks: 6, ap_ps_floor: 0.7,
    ap_rival_lag: 1, ps_market_sd: 0.5, bot_skill: 0.84 };
  await setp({ ...SIZES, autopilot_skill: 1 });   // the first weeks: an autopilot that knows the market as the engine does
  const near = (a, b, rel = 1e-6) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));

  // ---------- the pieces ----------
  const z = (await q(`select game.ap_z(0.93, 0.93, 0.84) as top, game.ap_z(1, 0.93, 0.84) as over, game.ap_z(0.84, 0.93, 0.84) as ref,
    game.ap_z(0.57, 0.93, 0.84) as low, game.ap_z(null, 0.93, 0.84) as none`))[0];
  ok('skill at or above the top means no error, the reference skill one measure of it, and it grows with the square root below',
    Number(z.top) === 0 && Number(z.over) === 0 && near(z.ref, 1) && near(z.low, 2) && Number(z.none) === 0, JSON.stringify(z));
  const lv = (await q(`select game.ap_lvl(1, 0.3, 0, 0.2, 0.45, 0) as start, game.ap_lvl(1, 0.3, 13, 0.2, 0.45, 0) as later,
    game.ap_lvl(1, 0.3, 4, 0.2, 0.45, 0.4) as seen, game.ap_lvl(0, 0.3, 0, 0.2, 0.45, 0) as knows, game.ap_lvl(1, 0.3, 4, 0.2, 0.06, 0) as study`))[0];
  ok('a route starts from its first guess; every flown week counts for more; a surer first guess lasts longer',
    near(lv.start, 0.2) && near(lv.later, 0.2 / (1 + 13 * 2.25)) && near(lv.seen, 0.1 * 0.2 + 0.9 * 0.1) && Number(lv.knows) === 0
    && Number(lv.study) > Number(lv.later) && near(lv.study, 0.2 / (1 + 4 * 0.04)), JSON.stringify(lv));
  const pe = (await q(`select game.ap_psb(1, 6, 0.7, 0, 0.5) as start, game.ap_psb(1, 6, 0.7, 6, 0.5) as six, game.ap_psb(1, 6, 0.7, 6000, 0.5) as late,
    game.ap_psb(0, 6, 0.7, 0, 0.5) as knows, game.ap_psb(1, 6, 0.7, 3, 1) as same, game.ap_psb(0.5, 6, 0.7, 0, 2) as half`))[0];
  ok('the price estimate starts at the region\'s, moves toward the market\'s own in the first weeks, and stops part of the way',
    near(pe.start, 1) && near(pe.six, Math.pow(0.5, 0.15)) && near(pe.late, Math.pow(0.5, 0.3), 1e-3) && Number(pe.knows) === 0.5
    && Number(pe.same) === 1 && near(pe.half, Math.sqrt(2)), JSON.stringify(pe));
  const ep = (await q(`select game.ap_eps(0, 0.4, '00000000-0000-0000-0000-000000000001', 10) as none,
    avg(game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w)) as mean, stddev_pop(game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w)) as sd,
    avg(exp(game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w))) as lvl,
    corr(game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w), game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w + 1)) filter (where w % 4 < 3) as block,
    corr(game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w), game.ap_eps(1, 0.4, '00000000-0000-0000-0000-000000000001', w + 8)) as far
    from generate_series(1, 4000) w`))[0];
  ok('a flight week\'s forecast error has the set spread and no bias in travellers, and runs in blocks of four weeks',
    Number(ep.none) === 0 && Math.abs(Number(ep.sd) - 0.4) < 0.03 && Math.abs(Number(ep.lvl) - 1) < 0.04
    && Number(ep.block) > 0.35 && Math.abs(Number(ep.far)) < 0.08, JSON.stringify(ep));

  // ---------- the truth: each market's own price sensitivity ----------
  const W = '00000000-0000-0000-0000-0000000043f0';
  const ps = (await q(`select count(*)::int as n, min(x.p) as lo, max(x.p) as hi, avg(x.p) as mean, stddev_pop(ln(x.p)) as sd,
      bool_and(x.p = game.market_ps($1, m.b, m.a)) as either_way, bool_and(game.market_psx($1, m.a, m.b, 0) = 1) as flat,
      avg((x.p <> game.market_psx('00000000-0000-0000-0000-0000000043f1', m.a, m.b, 0.5))::int) as other_world
    from public.markets m cross join lateral (select game.market_psx($1, m.a, m.b, 0.5) as p) x where m.zone = 'india'`, [W]))[0];
  ok('every city pair has its own price sensitivity in a world: around the region\'s, within bounds, the same either way round, another in another world',
    ps.n > 1000 && Number(ps.lo) >= 0.4 && Number(ps.hi) <= 2.5 && Math.abs(Number(ps.mean) - 1) < 0.05 && Math.abs(Number(ps.sd) - 0.5) < 0.05
    && ps.either_way === true && ps.flat === true && Number(ps.other_world) > 0.99, `${ps.n} pairs, ${Number(ps.lo).toFixed(2)} to ${Number(ps.hi).toFixed(2)}, mean ${Number(ps.mean).toFixed(3)}`);

  // ---------- a world ----------
  const P1 = '00000000-0000-0000-0000-0000000043a1', P2 = '00000000-0000-0000-0000-0000000043b1', ADMIN = '00000000-0000-0000-0000-0000000043c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 43', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 43', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4300')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4300', 'Learn Air', 'LN', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4300', 'Other Air', 'OT', 'DEL')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  // a thin market out of Mumbai that is much more price sensitive than the region (so autopilot's estimate sits below it)
  const thin = (await q(`select case when m.a = 'BOM' then m.b else m.a end as far, round(m.ref_fare)::int as ref, game.market_psx($1, m.a, m.b, 0.5) as psx
    from public.markets m where 'BOM' in (m.a, m.b) and m.zone = 'india' and m.km between 400 and 1500 and (m.n_biz + m.n_lei + m.n_bud) between 150 and 320
      and game.market_psx($1, m.a, m.b, 0.5) > 1.4 order by (m.n_biz + m.n_lei + m.n_bud) limit 1`, [W]))[0];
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
  await run(35);   // five weeks of selling with an autopilot that knows everything

  // ---------- what autopilot knows of each route ----------
  const kn = await q(`select k.*, r.id, (k.prior_err = k.prior_sd * game.hash_normal('lv:' || r.airline_id::text || least(r.origin, r.dest) || greatest(r.origin, r.dest))) as drawn,   -- (0059: by airline and pair)
      (select count(*) from public.route_weeks x where x.route_id = r.id and x.flown_e is not null and x.seats_e > 0)::int as flew
    from public.routes r left join game.route_knowledge k on k.route_id = r.id where r.world_id = $1`, [W]);
  ok('every route has a record of what autopilot knows: a rough first guess, no study, and the weeks it has flown',
    kn.length === 3 && kn.every((k) => k.prior_src === 'none' && near(k.prior_sd, 0.45) && k.drawn === true && k.flown === k.flew && k.flew >= 2 && Number(k.obs_sum) === 0 && k.since_week === 1),
    kn.map((k) => `${k.flown} flown, first guess ${Number(k.prior_err).toFixed(2)}`).join('; '));
  const b1 = await q(`select b.* from public.routes r cross join lateral game.ap_belief(r.id, 20) b where r.world_id = $1`, [W]);
  ok('at the top skill autopilot forecasts the expected travellers and prices with the market\'s own sensitivity',
    b1.length === 3 && b1.every((b) => Number(b.fcm) === 1 && Number(b.psb) === Number(b.psx) && Number(b.lvl) === 0), JSON.stringify(b1.map((b) => [b.fcm, b.psx])));
  const s1 = await q(`select s.* from public.route_week_scores s join public.routes r on r.id = s.route_id where r.world_id = $1`, [W]);
  ok('its flown weeks lose nothing to the price estimate or to rivals seen late; the gap is the forecast\'s and the selling way\'s',
    s1.length >= 6 && s1.every((s) => Number(s.c_ps) === 0 && Number(s.c_rv) === 0 && s.c_fc >= -1 && s.c_ot >= 0 && near(s.c_fc + s.c_ot, s.could - s.earned, 1e-3)),
    `${s1.length} flown weeks`);

  // ---------- one week of selling, tried under different settings and rolled back ----------
  const QUIET = { ap_fc_week_sd: 0, ap_obs_sd: 1e-6, ap_rival_lag: 0, ps_market_sd: 0 };   // every error size at nothing
  const trial = async (o, pre) => {
    await setp({ ...SIZES, ...o });
    await db.exec('begin');
    try {
      if (pre) await db.exec(pre);
      const bel = await q(`select h.route_id, h.week, b.fcm, b.psx, b.psb from public.route_weeks h cross join lateral game.ap_belief(h.route_id, h.week) b
        where h.world_id = $1 and h.week > 5`, [W]);
      for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
      const h = await q(`select h.route_id, h.week, (h.fc_b + h.fc_l + h.fc_u)::float8 as fc, h.price_s::float8 as ps, h.bid_e::float8 as bid,
          (h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as sold
        from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week = 6`, [W]);
      return h.map((x) => ({ ...x, ...bel.find((y) => y.route_id === x.route_id && y.week === x.week) }));
    } finally { await db.exec('rollback'); }
  };
  const key = (x) => x.route_id + ':' + x.week;
  const same = (a, b, f) => a.length === b.length && a.every((x) => { const y = b.find((v) => key(v) === key(x)); return y && f.every((k) => Number(x[k]) === Number(y[k])); });

  const top0 = await trial({ ...QUIET, autopilot_skill: 1 });
  const nil = await trial({ ...QUIET, autopilot_skill: 0.84 });
  ok('with every error size at nothing, the reference skill sells exactly as the top skill', top0.length > 100 && same(top0, nil, ['fc', 'ps', 'bid', 'sold']), `${top0.length} flight weeks on sale`);

  // the forecast: the travellers autopilot still expects are the market's, times its error for that route and flight week
  const fc = await trial({ ...QUIET, autopilot_skill: 0.84, ap_fc_week_sd: 0.4, ap_obs_sd: 0.3 });
  const fcr = fc.map((x) => ({ x, y: top0.find((v) => key(v) === key(x)) })).filter((p) => p.y.fc > 5 && p.x.fcm != null);   // (not the flight week first put on sale that week)
  ok('autopilot\'s forecast is the expected travellers times its error for the route and the flight week',
    fcr.length > 100 && fcr.every((p) => near(p.x.fc / p.y.fc, p.x.fcm, 1e-4)) && fcr.some((p) => p.x.fcm > 1.2) && fcr.some((p) => p.x.fcm < 0.8),
    `${fcr.length} flight weeks, errors ${Math.min(...fcr.map((p) => p.x.fcm)).toFixed(2)} to ${Math.max(...fcr.map((p) => p.x.fcm)).toFixed(2)}`);
  const tight = fcr.filter((p) => p.x.route_id === R && p.y.bid > 0 && Math.abs(p.x.fcm - 1) > 0.15);
  ok('where seats are short, expecting more travellers makes a seat worth more, and expecting fewer less',
    tight.length >= 5 && tight.filter((p) => (p.x.fcm > 1) === (p.x.bid > p.y.bid)).length >= 0.9 * tight.length, `${tight.length} flight weeks short of seats`);

  // the computer-run airlines sell on the same autopilot at their own level
  const bot = await trial({ ...QUIET, autopilot_skill: 0.84, bot_skill: 0.93, ap_fc_week_sd: 0.4, ap_obs_sd: 0.3 },
    `update public.airlines set is_ai = true where id = '${B}'`);
  const botr = bot.map((x) => ({ x, y: top0.find((v) => key(v) === key(x)) })).filter((p) => p.y.fc > 5 && p.x.fcm != null);
  ok('a computer-run airline at the top level forecasts the expected travellers while a player\'s autopilot beside it does not',
    botr.filter((p) => p.x.route_id === R2).length > 40 && botr.filter((p) => p.x.route_id === R2).every((p) => Number(p.x.fcm) === 1 && near(p.x.fc, p.y.fc, 1e-5))
    && botr.filter((p) => p.x.route_id === R).some((p) => Math.abs(p.x.fcm - 1) > 0.2) && botr.filter((p) => p.x.route_id === R).every((p) => near(p.x.fc / p.y.fc, p.x.fcm, 1e-4)));

  // the price estimate: the thin route's market is more price sensitive than the region; autopilot, part of the way from
  // the region's sensitivity, prices above what the market's own would give
  const top1 = await trial({ ...QUIET, autopilot_skill: 1, ps_market_sd: 0.5 });
  const pr = await trial({ ...QUIET, autopilot_skill: 0.84, ps_market_sd: 0.5 });
  const prt = pr.map((x) => ({ x, y: top1.find((v) => key(v) === key(x)) })).filter((p) => p.x.route_id === RT && p.x.week >= 12 && p.x.fcm != null && p.y.bid === 0 && p.x.bid === 0);
  ok('with seats to spare, an estimate below the market\'s own price sensitivity prices higher than the truth would',
    Number(thin.psx) > 1.4 && prt.length >= 20 && prt.every((p) => near(p.x.psx, thin.psx) && p.x.psb < p.x.psx * 0.95 && p.x.psb > 1 && near(p.x.fcm, 1) && p.x.ps > p.y.ps),
    `${prt.length} flight weeks; the market ${Number(thin.psx).toFixed(2)}, autopilot ${prt.length ? Number(prt[0].x.psb).toFixed(2) : '?'} of the region's; fare ${prt.length ? prt[0].x.ps : '?'} against ${prt.length ? prt[0].y.ps : '?'}`);

  // rivals seen late: flight weeks far out are priced once a week either way; nearer ones may differ
  const lag = await trial({ ...QUIET, autopilot_skill: 0.84, ap_rival_lag: 1 });
  ok('seeing rivals late changes nothing far from departure, where fares are set once a week',
    same(lag.filter((x) => x.week >= 6 + 16), nil.filter((x) => x.week >= 6 + 16), ['ps', 'bid', 'sold']));
  await setp({ ...SIZES, autopilot_skill: 0.84 });

  // ---------- nine weeks at the reference skill ----------
  await run(98);
  const s2 = await q(`select s.*, (s.route_id = $2) as thin from public.route_week_scores s join public.routes r on r.id = s.route_id
    where r.world_id = $1 and s.week >= 8 order by s.route_id, s.week`, [W, RT]);
  ok('each flown week\'s gap is shared between the forecast, the price estimate, rivals seen late and the selling way',
    s2.length >= 18 && s2.every((s) => s.c_ps >= 0 && s.c_rv >= 0 && s.c_ot >= 0 && s.c_fc >= -1 && near(s.c_fc + s.c_ps + s.c_rv + s.c_ot, s.could - s.earned, 1e-3)),
    `${s2.length} flown weeks`);
  ok('the thin route, priced above what its market would bear, loses to the price estimate',
    s2.filter((s) => s.thin).length >= 6 && s2.filter((s) => s.thin && s.c_ps > 0 && s.could > s.earned).length >= 5,
    s2.filter((s) => s.thin).map((s) => `${Math.round(100 * s.c_ps / s.could)}%`).join(' '));
  const fl = s2.filter((s) => s.thin).map((s) => s.flown);
  ok('a score says how many weeks the route had flown, one more each week', fl.every((n, i) => i === 0 || n === fl[i - 1] + 1) && fl[0] >= 4, fl.join(','));
  const k2 = await q(`select k.flown, k.obs_sum, (select count(*) from public.route_weeks x where x.route_id = k.route_id and x.flown_e is not null and x.seats_e > 0)::int as flew
    from game.route_knowledge k join public.routes r on r.id = k.route_id where r.world_id = $1`, [W]);
  ok('autopilot has counted every flown week', k2.every((k) => k.flown === k.flew && k.flew >= 11 && Number(k.obs_sum) === 0), k2.map((k) => k.flown).join(','));

  // a week whose travellers differ from the expected ones teaches it by that much
  await setp({ demand_noise_sd: 0.7 });
  const before = await q(`select k.route_id, k.flown, k.obs_sum from game.route_knowledge k join public.routes r on r.id = k.route_id where r.world_id = $1`, [W]);
  await run(105);
  const after = await q(`select k.route_id, k.flown, k.obs_sum,
      0.7 / sqrt(7) * game.hash_normal($1::uuid::text || least(r.origin, r.dest) || greatest(r.origin, r.dest) || '15') - 0.49 / 14 as swing
    from game.route_knowledge k join public.routes r on r.id = k.route_id where r.world_id = $1::uuid`, [W]);
  ok('a flown week with more or fewer travellers than expected moves what autopilot has learned by that much',
    after.every((a) => { const b = before.find((x) => x.route_id === a.route_id); return a.flown === b.flown + 1 && near(a.obs_sum - b.obs_sum, a.swing, 1e-6) && Math.abs(a.swing) > 1e-3; }),
    after.map((a) => Number(a.swing).toFixed(3)).join(', '));
  await setp({ demand_noise_sd: 0 });

  // ---------- the data bank, the admin value, and who may see what ----------
  await as(ADMIN);
  const d = await one(`select public.data_bank($1, 'BOM', $2, 12)`, [W, thin.far]);
  const air = d.airlines[0];
  ok('the data bank shows the market\'s own price sensitivity, what autopilot believes, and the gap by cause',
    near(d.sensitivity.market_factor, Number(thin.psx), 1e-3) && air.autopilot.flown_weeks >= 11 && near(air.autopilot.price_truth, Number(thin.psx), 1e-3)
    && air.autopilot.price_estimate < air.autopilot.price_truth && air.autopilot.first_guess === 'none' && typeof air.autopilot.forecast_pct === 'number'
    && air.score.causes && ['forecast', 'price_sensitivity', 'rival_fares', 'selling_way'].every((k) => typeof air.score.causes[k] === 'number')
    && air.score.causes.price_sensitivity > 0 && typeof air.score.flown_weeks === 'number', JSON.stringify(air.autopilot) + ' ' + JSON.stringify(air.score.causes));
  await q(`select public.admin_set_param('autopilot_skill', 0.9)`);
  ok('an admin sets autopilot\'s skill', Number(await one(`select num from public.game_params where key = 'autopilot_skill'`)) === 0.9);
  await as(P1);
  await t.fails('a player cannot set it', `select public.admin_set_param('autopilot_skill', 0.5)`, /admin/i);
  await as(null);
  const priv = (await q(`select has_table_privilege('authenticated', 'game.route_knowledge', 'select') as k, has_schema_privilege('authenticated', 'game', 'usage') as s,
    has_function_privilege('authenticated', 'game.ap_belief(uuid, int)', 'execute') as f`))[0];
  ok('players cannot read what autopilot knows', priv.k === false && priv.f === false, JSON.stringify(priv));
  await setp({ autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0 });
}
