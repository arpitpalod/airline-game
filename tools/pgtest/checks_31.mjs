// The first playtest fixes on the server (migration 0045, spec 14.36): on-time by operating style from the schedules it
// gives, the aircraft a style pushes past their window, a hub study only where a base can open, and the cut quote
// before a schedule change (what it would cut from flights already sold).
export async function checks31(t) {
  const { q, one, ok, fails, as } = t;
  await as(null);
  console.log('Playtest fixes: style preview, hub study at home, the cut quote (0045)');
  const W = await one(`with w as (insert into public.worlds (name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling)
    values ('Test 31', 0.5, 25, false, 13, true) returning id)
    insert into public.world_secrets (world_id, invite_code) select id, 'test3100' from w returning world_id`);
  const A = await one(`select public.found_airline('test3100', 'Cut Air', 'CQ', 'DEL')`);
  await q(`select public.admin_start_world($1)`, [W]);
  const cash = async () => Number(await one(`select cash_inr from public.airline_finance where airline_id = $1`, [A]));

  // 9. a hub study only where a base can open
  const c0 = await cash();
  await fails('a hub study of an airport abroad is refused', `select public.hub_study('${A}', 'DXB')`, /where you can open a base/);
  ok('and takes no money', (await cash()) === c0);

  // 1. one aircraft on Delhi–Mumbai, as many round trips as fit under Standard
  const [ac, reg] = Object.values((await q(`select id, reg from public.aircraft where airline_id = $1 order by reg limit 1`, [A]))[0]);
  const R = await one(`select public.open_route($1, 'DEL', 'BOM')`, [A]);
  let n = 0;
  for (let k = 30; k > 0 && !n; k--) {
    try { await q(`select public.set_rotation($1, $2, $3, $4)`, [A, ac, R, k]); n = k; } catch (e) { /* too many for its window */ }
  }
  const pv = await one(`select public.ops_preview($1)`, [A]);
  const st = (k) => pv.styles.find((s) => s.key === k);
  ok(`${n} round trips fit under Standard; none over`, n > 0 && st('standard').over === 0 && st('standard').over_list.length === 0, `${n}`);
  const p = st('punctual');
  ok('Punctual names the aircraft it pushes past its window, with its hours and on-time',
    p.over === 1 && p.over_list.length === 1 && p.over_list[0].reg === reg && p.over_list[0].hours > p.over_list[0].window
      && p.over_list[0].otp < 0.92, JSON.stringify(p.over_list));
  ok("so its on-time doesn't simply gain Punctual's 6 points", p.otp < st('standard').otp + 0.06 - 0.005, `${st('standard').otp} → ${p.otp}`);

  // 6, 7. the cut quote: to the eve of the first flights, when the first weeks are sold and within the notice
  for (let i = 0; i < 84; i++) await q(`select game.run_day($1)`, [W]);
  const quote = (kind, args = {}) => one(`select public.cut_quote($1, $2, $3, $4, $5, $6, $7)`,
    [A, ac, kind, args.route ?? null, args.trips ?? null, args.econ ?? null, args.biz ?? null]);
  const same = await quote('rotation', { route: R, trips: n });
  ok('no change, nothing cut', same.weeks === 0 && same.pax === 0 && same.comp_inr === 0, JSON.stringify(same));
  const none = await quote('rotation', { route: R, trips: 0 });
  const sold = Number(await one(`select sum(bk_be + bk_l + bk_u + bk_b) * 2 from public.route_weeks where route_id = $1 and flown_e is null`, [R]));
  ok('taking it off the route cuts every flight on sale and every passenger booked', none.flights === 2 * n * none.weeks && none.weeks >= 20
    && Math.abs(none.pax - sold) <= 2 && none.routes.length === 1 && none.routes[0].route_id === R, `${none.flights} flights, ${none.pax} of ${sold} passengers`);
  ok('the first weeks are within the notice: compensation on top of refunds', none.pax_notice > 0 && none.comp_inr > 0 && none.refund_inr > none.comp_inr,
    `${none.pax_notice} within ${none.notice_days} days, comp ${none.comp_inr}, refunds ${none.refund_inr}`);
  const fewer = await quote('rotation', { route: R, trips: n - 2 });
  ok('two fewer round trips cut four flights a week, and fewer passengers', fewer.flights === 4 * fewer.weeks && fewer.pax <= none.pax, JSON.stringify({ f: fewer.flights, w: fewer.weeks, p: fewer.pax }));
  const refit = await quote('refit', { econ: 150, biz: 0 });
  const rw = Math.ceil(Number(await one(`select num from public.game_params where key = 'refit_days'`)) / 7);
  ok('a refit cuts its flights while it is on the ground', refit.flights >= 2 * n && refit.flights <= 2 * n * (rw + 1) && refit.pax > 0, `${refit.flights} flights over ${refit.weeks} weeks`);
  const gone = await quote('remove');
  ok('returning it cuts the same as taking it off its only route', gone.flights === none.flights && gone.pax === none.pax, `${gone.pax} vs ${none.pax}`);

  // the quote against what the weekly selling then does: take it off the route and fly the notice out
  const comp0 = Number(await one(`select coalesce(sum(cancel_comp_inr), 0) from public.airline_weeks where airline_id = $1`, [A]));
  await q(`select public.set_rotation($1, $2, $3, 0)`, [A, ac, R]);
  for (let i = 0; i < Math.ceil((none.notice_days + 7) / 7) * 7; i++) await q(`select game.run_day($1)`, [W]);
  const paid = Number(await one(`select coalesce(sum(cancel_comp_inr), 0) from public.airline_weeks where airline_id = $1`, [A])) - comp0;
  ok('the compensation paid is close to the quote', paid > 0 && paid / none.comp_inr > 0.6 && paid / none.comp_inr < 1.4, `quoted ${none.comp_inr}, paid ${paid}`);
}
