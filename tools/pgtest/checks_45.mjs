// Studies feed autopilot, and each market as its airline's autopilot sees it (migration 0059, spec 14.47).
export async function checks45(t) {
  const { db, q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('Studies feed autopilot; markets as autopilot sees them (0059)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const ON = { autopilot_skill: 0.84, bot_skill: 0.84, ap_skill_top: 0.93, ap_skill_ref: 0.84, ap_fc_week_sd: 0.4, ap_prior_sd: 0.6, ap_obs_sd: 0.6,
    ap_ps_weeks: 6, ap_ps_floor: 0.7, ap_rival_lag: 1, ps_market_sd: 0 };
  await setp({ ...ON, autopilot_skill: 1, bot_skill: 1 });
  const near = (a, b, rel = 1e-6) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));
  const P1 = '00000000-0000-0000-0000-0000000045a1', P2 = '00000000-0000-0000-0000-0000000045b1', ADMIN = '00000000-0000-0000-0000-0000000045c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 45', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = '00000000-0000-0000-0000-0000000045f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 45', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4500')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4500', 'Study Air', 'SY', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4500', 'Guess Air', 'GU', 'BOM')`);

  // ---------- an autopilot that knows everything sees the truth; the table itself is closed ----------
  await as(P1);
  const seen0 = await one(`select public.markets_seen($1, array['BOM'])`, [A]);
  await as(null);
  const truth = await q(`select a, b, km::float8 as km, n_biz::float8 as n_biz, n_lei::float8 as n_lei, n_bud::float8 as n_bud, ref_fare::float8 as ref_fare from public.markets where 'BOM' in (a, b)`);
  const T = Object.fromEntries(truth.map((m) => [m.a + m.b, m]));
  ok('switched off, each market is seen as it is: the same travellers, fare and distance, and no range',
    seen0.length === truth.length && seen0.length > 100 && seen0.every((m) => { const x = T[m.a + m.b]; return x && m.n_biz === x.n_biz && m.n_lei === x.n_lei && m.n_bud === x.n_bud
      && m.ref_fare === x.ref_fare && m.km === x.km && m.est_src === 'known' && near(m.est_lo, m.est_hi) && near(m.est_lo, x.n_biz + x.n_lei + x.n_bud); }), `${seen0.length} markets out of Mumbai`);
  await as(P1);
  await t.fails('another airline\'s view is refused', `select public.markets_seen('${B}', array['BOM'])`, /Not your airline/);
  await as(ADMIN);
  const admSeen = await one(`select jsonb_array_length(public.markets_seen($1, array['BOM']))`, [B]);
  await as(null);
  // (this test database does not enforce row security; the app test reads the table as a player and as an admin)
  const pol = await q(`select polname, pg_get_expr(polqual, polrelid) as using_ from pg_policy where polrelid = 'public.markets'::regclass`);
  ok('the markets table itself is for admins only; an admin may see any airline\'s view',
    pol.length === 1 && pol[0].polname === 'read_admin' && /is_admin/.test(pol[0].using_) && Number(admSeen) === truth.length, JSON.stringify(pol.map((p) => p.polname)));
  await q(`select public.admin_start_world($1)`, [W]);

  // ---------- switched on: a guess with the widest doubt, then a quick study, then a full one ----------
  await setp(ON);
  const far = (await q(`select case when m.a = 'BOM' then m.b else m.a end as far, m.a, m.b, round(m.ref_fare)::int as ref, (m.n_biz + m.n_lei + m.n_bud)::float8 as tot, m.n_biz::float8 as nb
    from public.markets m where 'BOM' in (m.a, m.b) and m.zone = 'india' and m.km between 500 and 1500 and (m.n_biz + m.n_lei + m.n_bud) between 250 and 600
    order by (m.n_biz + m.n_lei + m.n_bud) desc limit 1`))[0];
  const see = async (who, uid) => { await as(uid); const l = await one(`select public.markets_seen($1, array[$2])`, [who, far.far]); await as(null); return l.find((m) => m.a === far.a && m.b === far.b); };
  const g = await see(A, P1), gB = await see(B, P2);
  const draw = Number(await one(`select game.hash_normal('lv:' || $1::uuid::text || $2 || $3)`, [A, far.a, far.b]));
  const regb = Number(await one(`select sum(n_biz) / sum(n_biz + n_lei + n_bud) from public.markets where zone = 'india'`));
  const tot = (m) => m.n_biz + m.n_lei + m.n_bud;
  ok('with no study a market is a rough guess: off by the airline\'s own draw, with the widest range, and the region\'s usual mix of travellers',
    g.est_src === 'none' && near(tot(g), far.tot * Math.exp(0.6 * draw), 1e-6) && near(g.est_lo, tot(g) * Math.exp(-1.2), 1e-6) && near(g.est_hi, tot(g) * Math.exp(1.2), 1e-6)
    && near(g.n_biz / tot(g), regb, 1e-6) && !near(tot(gB), tot(g), 1e-3) && g.ref_fare === gB.ref_fare,
    `truth ${Math.round(far.tot)} a day; this airline's guess ${Math.round(tot(g))} (${Math.round(g.est_lo)} to ${Math.round(g.est_hi)}), the other's ${Math.round(tot(gB))}`);

  await as(P1);
  await q(`select public.route_study($1, 'BOM', $2, 'quick')`, [A, far.far]);
  await as(null);
  const k1 = (await q(`select * from game.market_knowledge where airline_id = $1`, [A]))[0];
  const s1 = await see(A, P1);
  ok('a quick study becomes what autopilot knows of the market: its figure against the truth, sure to within about a third',
    k1 && k1.src === 'quick' && near(k1.sd, 0.175) && Math.abs(k1.err) < 1.3 && s1.est_src === 'quick' && near(tot(s1), far.tot * Math.exp(k1.err), 1e-6)
    && near(s1.est_hi / s1.est_lo, Math.exp(4 * 0.175), 1e-6) && s1.est_hi / s1.est_lo < g.est_hi / g.est_lo,
    `${Math.round(s1.est_lo)} to ${Math.round(s1.est_hi)} a day`);
  await as(P1);
  await q(`select public.route_study($1, 'BOM', $2, 'full')`, [A, far.far]);
  await as(null);
  const k2 = (await q(`select * from game.market_knowledge where airline_id = $1`, [A]))[0];
  const s2 = await see(A, P1);
  ok('a full study is surer and brings the market\'s own mix of travellers',
    k2.src === 'full' && near(k2.sd, 0.06) && s2.est_src === 'full' && near(s2.est_hi / s2.est_lo, Math.exp(4 * 0.06), 1e-6) && near(s2.n_biz / tot(s2), far.nb / far.tot, 1e-6) && near(tot(s2), far.tot * Math.exp(k2.err), 1e-6),
    `${Math.round(s2.est_lo)} to ${Math.round(s2.est_hi)} a day`);
  await as(P1);
  await q(`select public.route_study($1, 'BOM', $2, 'quick')`, [A, far.far]);
  await as(null);
  ok('a later, less sure study does not replace it', (await one(`select src from game.market_knowledge where airline_id = $1`, [A])) === 'full');

  // ---------- a route starts from what its airline knows ----------
  await as(P1);
  const RA = await one(`select public.open_route($1, 'BOM', $2, ${far.ref})`, [A, far.far]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [A, RA]);
  await as(P2);
  const RB = await one(`select public.open_route($1, 'BOM', $2, ${far.ref})`, [B, far.far]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, RB]);
  await as(null);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };
  await run(8);
  const rk = await q(`select k.route_id = $1 as a, k.prior_src, k.prior_err, k.prior_sd, k.flown from game.route_knowledge k where k.route_id in ($1, $2)`, [RA, RB]);
  const ka = rk.find((x) => x.a), kb = rk.find((x) => !x.a);
  const drawB = Number(await one(`select game.hash_normal('lv:' || $1::uuid::text || $2 || $3)`, [B, far.a, far.b]));
  ok('a route starts from its airline\'s study, or from the same rough guess the airline was shown',
    ka.prior_src === 'full' && near(ka.prior_err, k2.err) && near(ka.prior_sd, 0.06) && kb.prior_src === 'none' && near(kb.prior_err, 0.6 * drawB) && near(kb.prior_sd, 0.6)
    && near(tot(gB), far.tot * Math.exp(kb.prior_err), 1e-6), `${ka.prior_src} ${Number(ka.prior_err).toFixed(3)}; ${kb.prior_src} ${Number(kb.prior_err).toFixed(3)}`);
  const bel = await q(`select r.id = $1 as a, b.lvl, b.prior_src from public.routes r cross join lateral game.ap_belief(r.id, 20) b where r.id in ($1, $2)`, [RA, RB]);
  ok('so the studied route\'s forecast starts much nearer the truth than the unstudied one\'s could',
    near(bel.find((x) => x.a).lvl, k2.err) && near(bel.find((x) => !x.a).lvl, 0.6 * drawB) && bel.find((x) => x.a).prior_src === 'full');

  // a study bought for a route already on sale replaces its less sure first guess from the next week of selling
  await as(P2);
  await q(`select public.route_study($1, 'BOM', $2, 'quick')`, [B, far.far]);
  await as(null);
  const kB = (await q(`select * from game.market_knowledge where airline_id = $1`, [B]))[0];
  await run(15);
  const kb2 = (await q(`select prior_src, prior_err, prior_sd from game.route_knowledge where route_id = $1`, [RB]))[0];
  ok('a study bought for a route already on sale replaces its less sure first guess', kb2.prior_src === 'quick' && near(kb2.prior_err, kB.err) && near(kb2.prior_sd, 0.175), JSON.stringify(kb2));

  // once it flies, its own weeks count, and the range narrows further
  await run(85);
  const s3 = await see(B, P2);
  const kb3 = (await q(`select flown, prior_sd from game.route_knowledge where route_id = $1`, [RB]))[0];
  ok('once a route flies, the market is seen through its own flown weeks, with a narrower range',
    s3.est_src === 'flown' && kb3.flown >= 4 && near(s3.est_hi / s3.est_lo, Math.exp(4 / Math.sqrt(1 / 0.175 ** 2 + kb3.flown / 0.36)), 1e-6)
    && s3.est_hi / s3.est_lo < Math.exp(4 * 0.175), `${kb3.flown} weeks flown; ${Math.round(s3.est_lo)} to ${Math.round(s3.est_hi)} a day`);
  const priv = (await q(`select has_table_privilege('authenticated', 'game.market_knowledge', 'select') as k`))[0];
  ok('players cannot read what an airline knows of a market', priv.k === false);
  await setp({ autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0 });
}
