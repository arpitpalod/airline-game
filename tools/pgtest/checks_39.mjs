// The data bank (migration 0053, spec 14.41): a route's truth for any pair and flight week, worked out from what the
// selling engine uses, for game admins only and read only; and the airlines flying it.
export async function checks39(t) {
  const { q, one, ok, as, fails, w11Params } = t;
  await as(null);
  console.log('The data bank (0053)');
  for (const r of w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('event_fuel_prob_day', 'event_fx_prob_day',
    'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day',
    'late_delivery_prob', 'seat_limit_mult')`);
  await q(`update public.game_params set num = 52 where key = 'sale_weeks'`);
  const sd = Number(await one(`select num from public.game_params where key = 'demand_noise_sd'`));
  if (!(sd > 0)) await q(`update public.game_params set num = 0.12 where key = 'demand_noise_sd'`);   // a swing to look at
  const P1 = '00000000-0000-0000-0000-0000000039a1', P2 = '00000000-0000-0000-0000-0000000039b1', ADMIN = '00000000-0000-0000-0000-0000000039c1';
  for (const id of [P1, P2, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 39', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm)
    values ('Test 39', 0.5, 25, false, 0, true, 'v2') returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3900' from w returning world_id`);
  await as(P1);
  const A = await one(`select public.found_airline('test3900', 'Truth Air', 'TR', 'BOM')`);
  await as(P2);
  await one(`select public.found_airline('test3900', 'Other Air', 'OH', 'DEL')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const run = async (n) => { for (let i = 0; i < n; i++) await q(`select game.run_day($1)`, [W]); };
  const day = async () => Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  await as(P1);
  const ref = Math.round(Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`)));
  const R = await one(`select public.open_route($1, 'BOM', 'DEL', ${ref})`, [A]);
  const plane = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, plane, R]);
  await as(null);
  while (await day() < 15) await run(1);   // three weeks of selling
  const now = Number(await one(`select game.week_of($1)`, [(await day()) + 1]));

  // ---------- who may read it ----------
  await as(P1);
  await fails('a player cannot read the data bank', `select public.data_bank('${W}', 'BOM', 'DEL', ${now + 6})`, /Admins only/);
  await fails('a player cannot list its pairs', `select public.data_bank_pairs('${W}')`, /Admins only/);
  await as(ADMIN);
  const wk = now + 6;
  const d = await one(`select public.data_bank($1, 'del', 'bom', $2)`, [W, wk]);
  ok('an admin reads a flown pair, either way round', d.pair.a === 'BOM' && d.pair.b === 'DEL' && d.pair.week === wk && d.pair.week_now === now, JSON.stringify(d.pair));
  const pairs = await one(`select public.data_bank_pairs($1)`, [W]);
  ok('the picker lists the pairs flown in the world and its week', pairs.week === now && pairs.pairs.some((p) => p.a === 'BOM' && p.b === 'DEL' && p.airlines >= 1), JSON.stringify(pairs).slice(0, 200));
  await fails('a pair that is no market is refused', `select public.data_bank('${W}', 'BOM', 'BOM', ${wk})`, /There is no market/);
  await fails('week 0 is refused', `select public.data_bank('${W}', 'BOM', 'DEL', 0)`, /flight week is 1 or later/);

  // ---------- the travellers are the engine's ----------
  await as(null);
  const m = (await q(`select n_biz::float nb, n_lei::float nl, n_bud::float nu, km::float km, ref_fare::float ref from public.markets where a = 'BOM' and b = 'DEL'`))[0];
  const T = d.travellers;
  ok('the split is business, leisure and budget and adds up', Math.abs(T.share.business + T.share.leisure + T.share.budget - 1) < 0.002
    && Math.abs(T.truth.business + T.truth.leisure + T.truth.budget - T.truth.all) <= 2, JSON.stringify(T.share));
  // rebuild the expected week by hand from the kept data (season, growth, the world's size; no festival in this week or it shows)
  const g = (await q(`select (p->>'growth_year')::float gy, (p->>'season_start_month')::int ssm, (p->>'demand_noise_sd')::float sd
    from (select game.params_for($1) p) x`, [W]))[0];
  const month = ((g.ssm - 1 + Math.floor(((((wk - 1) * 7 + 3) % 364) * 12) / 364)) % 12) + 1;
  const s = (await q(`select biz::float b, lei::float l, bud::float u from public.season_factors where month = $1`, [month]))[0];
  const grow = Math.pow(1 + g.gy, ((wk - 1) * 7 + 3) / 364) * 0.5;
  const expB = 7 * m.nb * s.b * T.parts.festival.business * grow;
  ok('business travellers expected = 7 days x the pair x season x festival x growth x the world\'s size', Math.abs(T.expected.business - expB) <= 1, `${T.expected.business} vs ${expB.toFixed(1)}`);
  const nz = Number(await one(`select exp($1::float8 / sqrt(7) * game.hash_normal($2::text || 'BOM' || 'DEL' || $3::int) - $1::float8 ^ 2 / 14)`, [g.sd, W, wk]));
  ok('the truth = the expected week x hidden demand x the week\'s swing, the engine\'s own seed', Math.abs(T.parts.swing - nz) < 0.001
    && Math.abs(T.truth.business - T.expected.business * T.parts.hidden.business * nz) <= 2 && T.parts.hidden.business >= 1,
    // (hidden demand is 1 unless a hidden-demand event drawn at random in an earlier check file covers this pair and week:
    // seen once in six full runs on 11 Dec 2026, when "=== 1" failed; the product is what is checked)
    `swing ${T.parts.swing} vs ${nz.toFixed(3)}, hidden ${T.parts.hidden.business}, truth ${T.truth.business}`);
  const d2 = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, wk]);
  ok('asked twice, it answers the same', JSON.stringify(d2.travellers) === JSON.stringify(d.travellers) && JSON.stringify(d2.booking_curve) === JSON.stringify(d.booking_curve));
  const other = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, wk + 1]);
  ok('another week has its own swing', other.travellers.parts.swing !== T.parts.swing, `${other.travellers.parts.swing} / ${T.parts.swing}`);

  // ---------- the booking curve ----------
  const C = d.booking_curve;
  const rising = (a) => a.every((v, i) => i === 0 || v >= a[i - 1] - 1e-9);
  ok('the curve runs from 51 weeks out to departure and ends at everyone', C.weeks_out.length === 52 && C.weeks_out[0] === 51 && C.weeks_out[51] === 0
    && [C.business, C.leisure, C.budget, C.all].every((a) => rising(a) && Math.abs(a[51] - 1) < 0.001));
  const at = (a, n) => a[51 - n];
  ok('business books later than budget', at(C.business, 4) < at(C.budget, 4) && at(C.business, 12) < at(C.leisure, 12), `4 weeks out: business ${at(C.business, 4)}, budget ${at(C.budget, 4)}`);
  // against what the engine really sent: this week's arrivals for the flight week n weeks out = the curve's step
  const eng = (await q(`select c.n, c.b::float b from game.truth_curve($1, 0) c order by c.n`, [W]));
  ok('the curve\'s weekly steps add up to one for each type', Math.abs(eng.reduce((x, r) => x + r.b, 0) - 1) < 1e-6);

  // ---------- fares, sensitivity, connections ----------
  const F = d.fares;
  ok('the reference fare is the market\'s at the world\'s fare level', Math.abs(F.reference - m.ref * Number(await one(`select coalesce(fare_index, 1) from public.worlds where id = $1`, [W]))) <= 1, `${F.reference}`);
  const falls = F.at_fare.every((r, i) => i === 0 || r.all <= F.at_fare[i - 1].all);
  ok('fewer travellers at each higher fare, from half to twice the reference, never more than there are', falls && F.at_fare[0].pct === 50 && F.at_fare[F.at_fare.length - 1].pct === 200 && F.at_fare[0].all <= T.truth.all + 1, `${F.at_fare[0].all} .. ${F.at_fare[F.at_fare.length - 1].all}`);
  const S = d.sensitivity;
  ok('budget travellers react most to a fare 10% up, business least', S.fall_pct.budget > S.fall_pct.leisure && S.fall_pct.leisure > S.fall_pct.business && S.fall_pct.business > 0, JSON.stringify(S.fall_pct));
  ok('close to departure the mix is more business, so bookings fall less', S.by_weeks_out.length === 4 && S.by_weeks_out[0].business_share > S.by_weeks_out[3].business_share
    && S.by_weeks_out[0].fall_pct < S.by_weeks_out[3].fall_pct, JSON.stringify(S.by_weeks_out));
  ok('an airline 10% dearer keeps under half the flyers, budget least', S.switch_keep_pct.budget < S.switch_keep_pct.business && S.switch_keep_pct.business < 50, JSON.stringify(S.switch_keep_pct));
  const X = d.connections;
  ok('pairs that could flow over the route are named, with the other sector and the way round', X.could_flow.length > 0 && X.could_flow.length <= 12
    && X.could_flow.every((r) => / – /.test(r.pair) && ['BOM', 'DEL'].includes(r.change_at) && r.detour_pct <= 150 && r.travellers >= 0)
    && X.could_flow.every((r, i) => i === 0 || r.travellers <= X.could_flow[i - 1].travellers), JSON.stringify(X.could_flow[0]));
  ok('a stop costs business travellers most', X.stop_pct_of_fare.business > X.stop_pct_of_fare.leisure && X.stop_pct_of_fare.leisure > X.stop_pct_of_fare.budget);

  // ---------- the year, the study, the limits ----------
  ok('a year of weeks from now, each with what airlines expect and the truth', d.year.length === 52 && d.year[0].week === now && d.year.every((y) => y.expected > 0 && y.truth > 0 && Array.isArray(y.festival)));
  const yw = d.year.find((y) => y.week === wk);
  ok('the year\'s week agrees with the week itself', Math.abs(yw.truth - T.truth.all) <= 2 && Math.abs(yw.expected - T.expected.all) <= 2, `${yw.truth} / ${T.truth.all}`);
  ok('a flown pair: what a study would report, before its error', d.study.flown === true && d.study.flying_day > 0 && d.study.quick_width > d.study.full_width && d.study.next_quarter > 0, JSON.stringify(d.study));
  ok('the airports\' runways and slots', d.limits.airports.length === 2 && d.limits.airports.every((a) => a.runway_class >= 1) && d.limits.seats_between_countries === null);

  // ---------- an unflown pair is there all the same ----------
  await as(ADMIN);
  const u = await one(`select public.data_bank($1, 'BLR', 'IXC', $2)`, [W, wk]);
  ok('a pair nobody flies has its truth too, and no airlines', u.pair.a === 'BLR' && u.travellers.truth.all > 0 && u.booking_curve.all.length === 52 && u.airlines.length === 0 && u.study.flown === false && u.study.untapped_day >= 0, JSON.stringify(u.study));
  const intl = await one(`select public.data_bank($1, 'BOM', 'DXB', $2)`, [W, wk]);
  ok('an international pair names the country whose seats are limited', intl.pair.international === true && intl.limits.seats_between_countries && intl.limits.seats_between_countries.country.length > 0, JSON.stringify(intl.limits.seats_between_countries));
  const past = await one(`select public.data_bank($1, 'BOM', 'DEL', 1)`, [W]);
  ok('a week already flown is there too', past.pair.flown === true && past.travellers.truth.all > 0);

  // ---------- the airlines flying it ----------
  await as(null);
  const rw = (await q(`select trips::float trips, seats_e::float se, seats_b::float sb, price_e pe, round(bk_l)::float bl, round(rev_e + rev_b)::float rev, sold_n
    from public.route_weeks where route_id = $1 and week = $2`, [R, wk]))[0];
  const al = d.airlines.filter((x) => x.code === 'TR');
  ok('computer-run airlines on the pair are listed too', d.airlines.length >= 1 && d.airlines.every((x) => typeof x.computer === 'boolean' && x.flights > 0), `${d.airlines.length} airlines`);
  ok('each airline on it: flights, seats, bookings by traveller, fares and money, as kept for that flight week', al.length === 1 && al[0].code === 'TR' && al[0].computer === false
    && al[0].flights === rw.trips && al[0].seats_economy === rw.se && al[0].fares.saver === rw.pe && al[0].booked.leisure === rw.bl && al[0].revenue === rw.rev
    && al[0].seat_km === Math.round((rw.se + rw.sb) * m.km) && al[0].curve.sold.length === rw.sold_n.length && al[0].flown === null, JSON.stringify(al[0]).slice(0, 260));
  await as(P1);
  await q(`select public.set_rm_weeks($1, $2, $3, $3, '{"demand_pct": 20}')`, [A, R, wk]);
  await as(ADMIN);
  const h = await one(`select public.data_bank($1, 'BOM', 'DEL', $2)`, [W, wk]);
  const hb = h.airlines.find((x) => x.code === 'TR').by_hand;
  ok('a lever set by hand for that week shows', hb && hb.demand_pct === 20, JSON.stringify(hb));

  // ---------- nothing was written ----------
  await as(null);
  const prov = await q(`select p.proname, p.provolatile from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'public' and p.proname in ('data_bank', 'data_bank_pairs')) or (n.nspname = 'game' and p.proname in ('truth_route', 'truth_curve'))`);
  ok('all four functions are read-only (stable)', prov.length === 4 && prov.every((r) => r.provolatile === 's'), JSON.stringify(prov));
  await q(`update public.game_params set num = $1 where key = 'demand_noise_sd'`, [sd]);
}
