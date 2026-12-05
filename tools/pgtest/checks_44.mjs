// A new airline starts on a price list (migration 0058, spec 14.46): every route at the reference fare for the whole
// sale, Saver sold to the last day, no overbooking; its three quick wins across the network; what each is worth from
// its own flown weeks; and who starts how. The world has no swing, no hidden demand and no events.
export async function checks44(t) {
  const { db, q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('A new airline starts on a price list (0058)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  // as the migration leaves the table (run.mjs sets the older checks' airlines to start as they did before it)
  await db.exec(`alter table public.airline_rm alter column pricing set default 'list', alter column overbook set default 'off', alter column saver_days set default 0`);
  const P1 = '00000000-0000-0000-0000-0000000044a1', P2 = '00000000-0000-0000-0000-0000000044b1';
  for (const id of [P1, P2]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  const W = '00000000-0000-0000-0000-0000000044f0';
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 44', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test4400')`, [W]);
  await as(P1);
  const A = await one(`select public.found_airline('test4400', 'List Air', 'LI', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4400', 'Auto Air', 'AU', 'BOM')`);
  await as(null);
  const start = await q(`select a.code, n.pricing, n.overbook, n.saver_days, n.policy from public.airline_rm n join public.airlines a on a.id = n.airline_id where a.world_id = $1 order by a.code`, [W]);
  ok('a new airline starts on the price list, Saver sold to the last day, no overbooking',
    start.length === 2 && start.every((x) => x.pricing === 'list' && x.overbook === 'off' && x.saver_days === 0 && x.policy === 'balanced'), JSON.stringify(start));

  // the same tight market for both: one keeps the price list, the other takes the three quick wins at once
  const m = (await q(`select round(ref_fare)::int as ref, ref_fare::float8 as rf from public.markets where a = 'BOM' and b = 'DEL'`))[0];
  await as(P1);
  const RA = await one(`select public.open_route($1, 'BOM', 'DEL', ${m.ref})`, [A]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [A, RA]);
  await t.fails('a pricing other than the price list or autopilot is refused', `select public.set_pricing('${A}', 'cheap')`, /price list or autopilot/);
  await t.fails('nor another airline\'s', `select public.set_pricing('${B}', 'autopilot')`, /./);
  await as(P2);
  const RB = await one(`select public.open_route($1, 'BOM', 'DEL', ${m.ref})`, [B]);
  await q(`select public.set_rotation($1, (select id from public.aircraft where airline_id = $1 order by reg limit 1), $2, 7)`, [B, RB]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await q(`select public.set_rm_network($1, null, 'standard', 7)`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const run = async (to) => { while (await day() < to) await q(`select game.run_day($1)`, [W]); };
  await run(70);   // ten weeks: flight weeks 3 to 10 flown

  const fi = Number(await one(`select coalesce(fare_index, 1)::float8 from public.worlds where id = $1`, [W]));
  const list = Math.round(m.rf * fi / 10) * 10;
  const h = await q(`select h.route_id = $1 as a, count(*)::int as n, min(h.price_s)::int as lo, max(h.price_s)::int as hi, bool_and(h.saver_open) as open_,
      min(h.ob)::float8 as ob_lo, max(h.ob)::float8 as ob_hi, max(h.price_b)::int as biz, min(h.price_f - h.price_s)::int as flexi, bool_or(h.bid_e > 0) as worth
    from public.route_week_history h where h.route_id in ($1, $2) and h.sell_week >= 2 group by 1 order by 1 desc`, [RA, RB]);
  const ha = h.find((x) => x.a), hb = h.find((x) => !x.a);
  ok('on the price list every flight week sells at the reference fare for the whole sale, whatever a seat is worth',
    ha.n > 400 && ha.lo === list && ha.hi === list && ha.worth === true && (ha.biz == null || ha.biz === Math.round(m.rf * fi * 3.5 / 10) * 10) && ha.flexi > 0,
    `${ha.n} weeks of selling at ${ha.lo} to ${ha.hi}; the list ${list}; business ${ha.biz}, Flexi ${ha.flexi} above, a seat worth something ${ha.worth}`);
  ok('its Saver is on sale to the last day and it does not overbook; the other airline closes Saver and overbooks',
    ha.open_ === true && ha.ob_lo === 0 && ha.ob_hi === 0 && hb.open_ === false && hb.ob_hi > 0, JSON.stringify([ha.open_, ha.ob_hi, hb.open_, hb.ob_hi]));
  ok('autopilot moves the other airline\'s fares', hb.hi > hb.lo && hb.hi > list, `${hb.lo} to ${hb.hi}`);
  const sc = await q(`select s.route_id = $1 as a, count(*)::int as n, sum(s.earned)::float8 as earned, sum(s.could)::float8 as could, sum(s.c_ot)::float8 as way
    from public.route_week_scores s where s.route_id in ($1, $2) and s.week >= 6 group by 1`, [RA, RB]);
  const sa = sc.find((x) => x.a), sb = sc.find((x) => !x.a);
  ok('where seats are short the price list earns well below autopilot, and the score puts the loss on the way of selling',
    sa.n >= 4 && sa.earned / sa.could < 0.9 && sb.earned / sb.could > sa.earned / sa.could + 0.05 && sa.way > 0.5 * (sa.could - sa.earned),
    `price list ${(100 * sa.earned / sa.could).toFixed(0)}%, autopilot ${(100 * sb.earned / sb.could).toFixed(0)}% of what each could earn`);

  // what each quick win is worth, from the airline's own last four flown weeks
  await as(P1);
  const w = await one(`select public.quick_wins($1)`, [A]);
  const exp = (await q(`with l as (select route_id, week, seats_e, noshow, flown_e from public.route_weeks where route_id = $1 and flown_e is not null order by week desc limit 4)
    select (select round(sum(s.earned::float8)::numeric) from l join public.route_week_scores s using (route_id, week)) as took,
           (select round(sum(s.could::float8)::numeric) from l join public.route_week_scores s using (route_id, week)) as could,
           (select round(sum(h.b_bs)::float8::numeric) from l join public.route_week_history h on h.route_id = l.route_id and h.week = l.week and h.sell_week >= l.week - 1) as biz,
           (select round(sum(least(l.noshow, greatest(0, l.seats_e - l.flown_e)))::float8::numeric) from l where l.flown_e + l.noshow >= 0.98 * l.seats_e) as empty`, [RA]))[0];
  ok('the quick wins come with what each is worth from the airline\'s own flights: money taken against what it could, business travellers on Saver, seats empty to no-shows',
    w.pricing === 'list' && w.overbook === 'off' && w.saver_days === 0 && w.weeks === 4 && w.routes === 1 && Number(w.took) === Number(exp.took)
    && Number(w.could) === Number(exp.could) && w.could > w.took && Number(w.business_on_saver) === Number(exp.biz ?? 0) && w.below_flexi >= 0
    && Number(w.no_show_seats) === Number(exp.empty) && w.no_show_seats > 0 && w.denied === 0, JSON.stringify(w));
  await t.fails('nobody else\'s quick wins', `select public.quick_wins('${B}')`, /Not your airline/);

  // the three taps
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await q(`select public.set_rm_network($1, null, null, 7)`, [A]);
  await q(`select public.set_rm_network($1, null, 'standard', null)`, [A]);
  await as(null);
  const after = (await q(`select pricing, overbook, saver_days from public.airline_rm where airline_id = $1`, [A]))[0];
  ok('the three choices are saved', after.pricing === 'autopilot' && after.overbook === 'standard' && after.saver_days === 7, JSON.stringify(after));
  await run(84);
  const h2 = (await q(`select min(h.price_s)::int as lo, max(h.price_s)::int as hi, bool_and(h.saver_open) as open_, max(h.ob)::float8 as ob
    from public.route_week_history h where h.route_id = $1 and h.sell_week = 12`, [RA]))[0];
  ok('from the next week of selling autopilot moves its fares, Saver closes before departure and it overbooks',
    h2.hi > h2.lo && h2.open_ === false && h2.ob > 0, JSON.stringify(h2));
  await as(P1);
  await q(`select public.set_rm_network($1, null, null, 0)`, [A]);
  await q(`select public.set_pricing($1, 'list')`, [A]);
  await as(null);
  ok('an airline may go back to the price list, and to Saver sold to the last day',
    (await one(`select pricing || ':' || saver_days from public.airline_rm where airline_id = $1`, [A])) === 'list:0');

  // who starts how: the computer-run airlines never use the price list, whatever a row says
  await db.exec('begin');
  let bot;
  try {
    await q(`update public.airlines set is_ai = true where id = $1`, [A]);
    for (let i = 0; i < 7; i++) await q(`select game.run_day($1)`, [W]);
    bot = (await q(`select min(h.price_s)::int as lo, max(h.price_s)::int as hi from public.route_week_history h where h.route_id = $1 and h.sell_week = 13`, [RA]))[0];
  } finally { await db.exec('rollback'); }
  ok('a computer-run airline sells on autopilot whatever its row says', bot.hi > bot.lo, JSON.stringify(bot));
  const trig = await one(`select count(*) from pg_trigger where tgrelid = 'public.airlines'::regclass and tgname = 'airlines_rm_new'`);
  const cons = await one(`select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.airline_rm'::regclass and conname = 'airline_rm_saver_days_check'`);
  ok('every player\'s airline gets its row when founded; Saver may stay on sale to the last day', Number(trig) === 1 && /\b0\b/.test(cons), cons);
  await db.exec(`alter table public.airline_rm alter column pricing set default 'autopilot', alter column overbook set default 'standard', alter column saver_days set default 7`);
}
