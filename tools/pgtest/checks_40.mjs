// Every flight week kept, and its week-by-week history (migration 0054, spec 14.42): flown flight weeks are no longer
// deleted; game.rm_history writes one row per route, flight week and week of selling, and never changes it; the
// world's week keeps the fare level; the data bank shows both.
export async function checks40(t) {
  const { q, one, ok, as, w11Params } = t;
  await as(null);
  console.log('Every flight week kept, week by week (0054)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  // the old rule deleted a flight week rm_history_weeks after it flew: at 1 it would bite within this short run
  const keep0 = Number(await one(`select num from public.game_params where key = 'rm_history_weeks'`));
  await q(`update public.game_params set num = 1 where key = 'rm_history_weeks'`);
  const P1 = '00000000-0000-0000-0000-0000000040a1', P2 = '00000000-0000-0000-0000-0000000040b1', ADMIN = '00000000-0000-0000-0000-0000000040c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 40', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ('Test 40', 0.5, 25, false, 0, true, 'v2', 0) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test4000' from w returning world_id`);
  await as(P1);
  const A = await one(`select public.found_airline('test4000', 'Keep Air', 'KP', 'BOM')`);
  await as(P2);
  const B = await one(`select public.found_airline('test4000', 'Rival Air', 'RV', 'DEL')`);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  // routes and flights while the world is in setup: on sale from the first week of selling however the world starts
  await as(P1);
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const p1 = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, p1, R]);
  await as(P2);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BOM', ${ref})`, [B]);
  const p2 = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [B, p2, R2]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const run = async (n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const sellWeek = async () => Number(await one(`select max(week) from public.world_weeks where world_id = $1`, [W]));
  await as(null);
  while (await day() < 15) await run(1);   // three weeks of selling
  const s3 = await sellWeek();

  // ---------- one row per flight week on sale, each week of selling ----------
  const n3 = (await q(`select (select count(*) from public.route_week_history where route_id = $1 and sell_week = $2) as h,
      (select count(*) from public.route_weeks where route_id = $1 and week >= $2 and seats_e > 0) as w,   -- the week now flying sold in its last week too
      (select count(*) from public.route_week_history where route_id = $1) as all_,
      (select count(distinct sell_week) from public.route_week_history where route_id = $1) as weeks,
      (select min(sell_week) from public.route_week_history where route_id = $1) as first,
      (select min(week - sell_week) from public.route_week_history where route_id = $1) as lo,
      (select max(week - sell_week) from public.route_week_history where route_id = $1) as hi`, [R, s3]))[0];
  ok('a week of selling writes one row for every flight week on sale', Number(n3.h) > 40 && Number(n3.h) === Number(n3.w), `${n3.h} rows for ${n3.w} flight weeks with seats`);
  ok('each week of selling adds its own rows, from this week out to a year ahead', Number(n3.weeks) === s3 - Number(n3.first) + 1 && Number(n3.weeks) >= 2 && Number(n3.all_) > Number(n3.h) && Number(n3.lo) >= 0 && Number(n3.hi) === 51,
    `${n3.all_} rows over ${n3.weeks} weeks of selling, ${n3.lo} to ${n3.hi} weeks out`);

  // ---------- the rows add up to the flight week's running totals ----------
  const wk = s3 + 2;   // a near flight week both airlines sell
  const sums = (await q(`select sum(h.b_bs + h.b_bf + h.b_cb) as be, sum(h.b_ls + h.b_lf + h.b_cl) as l, sum(h.b_us + h.b_uf + h.b_cu) as u, sum(h.b_bb) as b,
      sum(h.b_bf + h.b_lf + h.b_uf) as f, sum(h.rev_e + h.rev_b) as rev, sum(h.lost) as lost, count(*) as n
      from public.route_week_history h where h.route_id = $1 and h.week = $2`, [R, wk]))[0];
  const tot = (await q(`select bk_be::float8 as be, bk_l::float8 as l, bk_u::float8 as u, bk_b::float8 as b, coalesce(bk_f, 0)::float8 as f, (rev_e + rev_b)::float8 as rev,
      spill::float8 as lost, price_e, price_f, saver_open, bid_e::float8 as bid_e, exp_e::float8 as exp_e, seats_e::float8 as se
      from public.route_weeks where route_id = $1 and week = $2`, [R, wk]))[0];
  const near = (a, b, rel = 1e-4) => Math.abs(Number(a) - Number(b)) <= rel * Math.max(1, Math.abs(Number(b)));
  ok('bookings by traveller type, week by week, add up to the flight week\'s totals', Number(sums.n) === Number(n3.weeks) && Number(tot.be) + Number(tot.l) + Number(tot.u) > 1
    && near(sums.be, tot.be) && near(sums.l, tot.l) && near(sums.u, tot.u) && near(sums.b, tot.b) && near(sums.f, tot.f),
    `business ${Number(sums.be).toFixed(2)} of ${tot.be.toFixed(2)}, leisure ${Number(sums.l).toFixed(2)} of ${tot.l.toFixed(2)}, budget ${Number(sums.u).toFixed(2)} of ${tot.u.toFixed(2)}`);
  ok('the money taken and the travellers turned away add up too', near(sums.rev, tot.rev) && near(sums.lost, tot.lost), `Rs ${Math.round(sums.rev)} of ${Math.round(tot.rev)}; turned away ${Number(sums.lost).toFixed(1)} of ${tot.lost.toFixed(1)}`);
  const last = (await q(`select * from public.route_week_history where route_id = $1 and week = $2 and sell_week = $3`, [R, wk, s3]))[0];
  ok('the latest row carries the totals so far, the fares on sale, the seat value and the forecast', near(last.t_be, tot.be) && near(last.t_l, tot.l) && near(last.t_u, tot.u)
    && last.price_s === tot.price_e && last.price_f === tot.price_f && last.saver_open === tot.saver_open && near(last.bid_e, tot.bid_e, 0.01)
    && near(last.exp_e, tot.exp_e, 0.01) && near(last.seats_e, tot.se) && Number(last.fc_b) >= 0 && Number(last.fc_l) >= 0 && Number(last.fc_u) >= 0,
    `Saver ${last.price_s}, Flexi ${last.price_f}, seat value ${Math.round(last.bid_e)}, still expected on the market ${Math.round(Number(last.fc_b) + Number(last.fc_l) + Number(last.fc_u))}`);
  ok('and the settings in force: the selling way, overbooking, when Saver closes, nothing set by hand', last.policy === 'balanced' && near(last.ob, 0.7, 0.001) && last.saver_days === 7
    && last.demand_pct === 0 && last.by_hand === false && last.fare_min === null && last.fare_max === null, `${last.policy}, overbooking ${last.ob}, Saver closes ${last.saver_days} days out`);

  // ---------- the lowest rival fare ----------
  const rv = (await q(`select case when saver_open then price_e else price_f end as low, seats_e::float8 as se from public.route_weeks where route_id = $1 and week = $2`, [R2, wk]))[0];
  ok('the lowest fare a rival has on sale for that flight week is kept', Number(rv.se) > 0 && last.rival_low === rv.low, `rival ${rv.low}, kept ${last.rival_low}`);
  const alone = await one(`select count(*) from public.route_week_history h where h.route_id = $1 and h.rival_low is null
    and not exists (select 1 from public.route_week_history o where o.route_id = $2 and o.week = h.week and o.sell_week = h.sell_week and o.seats_e > 0)`, [R, R2]);
  const withRival = await one(`select count(*) from public.route_week_history h where h.route_id = $1 and h.rival_low is null
    and exists (select 1 from public.route_week_history o where o.route_id = $2 and o.week = h.week and o.sell_week = h.sell_week and o.seats_e > 0)`, [R, R2]);
  ok('and it is empty only where the airline sells alone', Number(withRival) === 0, `${alone} rows alone, ${withRival} with a rival and no fare`);

  // ---------- a setting made by hand shows from the next week of selling ----------
  await as(P1);
  await q(`select public.set_rm_weeks($1, $2, $3, $3, '{"demand_pct": 20}')`, [A, R, wk + 3]);
  await as(null);
  const before = await one(`select md5(string_agg(h::text, '|' order by h.route_id, h.week, h.sell_week)) from public.route_week_history h
    join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week <= $2`, [W, s3]);
  while (await day() < 36) await run(1);   // three more weeks of selling
  const s6 = await sellWeek();
  const firstFlown = Number(await one(`select min(week) from public.route_weeks where route_id = $1 and flown_e is not null`, [R]));
  const hand = await q(`select week, sell_week, demand_pct, by_hand from public.route_week_history where route_id = $1 and sell_week = $2 and week in ($3, $4) order by week`, [R, s3 + 1, wk + 2, wk + 3]);
  ok('a forecast moved by hand is on that flight week\'s next row, and on no other', hand.length === 2 && hand[0].by_hand === false && hand[0].demand_pct === 0
    && hand[1].by_hand === true && hand[1].demand_pct === 20, JSON.stringify(hand));
  const after = await one(`select md5(string_agg(h::text, '|' order by h.route_id, h.week, h.sell_week)) from public.route_week_history h
    join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week <= $2`, [W, s3]);
  ok('rows already written never change', before === after && s6 >= s3 + 3, `${s3} weeks of rows unchanged after ${s6 - s3} more weeks`);

  // ---------- flown flight weeks stay ----------
  const kept = (await q(`select (select count(*) from public.route_weeks where route_id = $1 and week = $2 and flown_e is not null) as w,
      (select count(*) from public.route_week_history where route_id = $1 and week = $2) as h,
      (select count(*) from public.route_weeks where route_id = $1 and flown_e is not null) as flown`, [R, firstFlown]))[0];
  ok('a flown flight week is kept past the old limit, with its history', firstFlown < s6 - 1 && Number(kept.w) === 1 && Number(kept.h) >= 1 && Number(kept.flown) >= s6 - firstFlown,
    `week ${firstFlown} flown, now selling week ${s6}: ${kept.flown} flown weeks kept, ${kept.h} history rows for the first`);
  const src = await one(`select prosrc from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'game' and p.proname = 'sell_insights'`);
  ok('nothing in the week\'s close deletes flight weeks any more', !/delete from public\.route_weeks/.test(src));

  // ---------- the world's week ----------
  const ww = await q(`select week, fare_index::float8 as fi, fuel_inr_kg::float8 as fuel, fx_inr_usd::float8 as fx from public.world_weeks where world_id = $1 order by week`, [W]);
  const wn = (await q(`select coalesce(fare_index, 1)::float8 as fi, fuel_inr_kg::float8 as fuel from public.worlds where id = $1`, [W]))[0];
  ok('one row per world and week of selling: the fare level, fuel and the rupee', ww.length === s6 && ww[0].week === 1 && near(ww[ww.length - 1].fi, wn.fi) && near(ww[ww.length - 1].fuel, wn.fuel)
    && ww.every((r) => r.fi > 0 && r.fx > 0), `${ww.length} weeks; latest fare level ${ww[ww.length - 1].fi.toFixed(3)}, fuel ${ww[ww.length - 1].fuel.toFixed(1)}`);

  // ---------- who may read ----------
  const pol = await q(`select tablename, policyname, cmd, qual from pg_policies where schemaname = 'public' and tablename in ('route_week_history', 'world_weeks') order by tablename`);
  const rls = await q(`select relname, relrowsecurity from pg_class where relname in ('route_week_history', 'world_weeks') and relnamespace = 'public'::regnamespace order by relname`);
  const grants = await q(`select table_name, privilege_type from information_schema.role_table_grants
    where table_schema = 'public' and table_name in ('route_week_history', 'world_weeks') and grantee in ('anon', 'authenticated') order by 1, 2`);
  ok('players read only their own routes\' history, admins the world\'s weeks, and nobody writes either', pol.length === 2 && pol.every((p) => p.cmd === 'SELECT')
    && /user_id/.test(pol[0].qual) && /is_admin/.test(pol[1].qual) && rls.length === 2 && rls.every((r) => r.relrowsecurity)
    && grants.length === 2 && grants.every((g) => g.privilege_type === 'SELECT'), JSON.stringify(grants));

  // ---------- the data bank shows it ----------
  await as(ADMIN);
  const d = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, wk + 6]);
  const hk = d.airlines.find((x) => x.code === 'KP').history;
  const hrows = await q(`select week - sell_week as n, round((b_bs + b_bf + b_cb)::numeric, 1)::float8 as biz, price_s, rival_low from public.route_week_history
    where route_id = $1 and week = $2 order by sell_week desc`, [R, wk + 6]);
  ok('the data bank lists each airline\'s rows for the flight week, nearest first', hk.length === hrows.length && hk.length >= 3 && hk[0].weeks_out === hrows[0].n
    && hk[0].weeks_out < hk[hk.length - 1].weeks_out && hk[0].business === hrows[0].biz && hk[0].saver === hrows[0].price_s && hk[0].rival_low === hrows[0].rival_low
    && typeof hk[0].leisure === 'number' && typeof hk[0].taken === 'number' && typeof hk[0].by_hand === 'boolean', JSON.stringify(hk[0]));
  await as(null);
  await q(`update public.world_weeks set fare_index = 1.2 where world_id = $1 and week = 2`, [W]);
  await as(ADMIN);
  const past = await one(`select public.data_bank($1, 'BOM', 'DEL', 2)`, [W]);
  const ahead = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, s6 + 20]);
  ok('a past week shows its fares at that week\'s own fare level, a week ahead at today\'s', past.fares.reference === Math.round(ref * 1.2) && ahead.fares.reference === Math.round(ref * wn.fi),
    `week 2 reference ${past.fares.reference}, week ${s6 + 20} reference ${ahead.fares.reference}`);

  // ---------- the first engine keeps none ----------
  await as(null);
  const v1 = await one(`select count(*) from public.route_week_history h join public.routes r on r.id = h.route_id join public.worlds w on w.id = r.world_id where w.rm <> 'v2'`);
  ok('worlds on the first engine write no history (the older checks are unchanged)', Number(v1) === 0);
  await q(`update public.game_params set num = $1 where key = 'rm_history_weeks'`, [keep0]);
}
