// Week-by-week sales at three more levels (migration 0076, spec 14.65): a connection, a city pair and the whole world,
// each a row per flight week and week of selling; the levels checked against each other; old rows moving to files.
export async function checks60(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('Week-by-week sales: connections, city pairs, the world (0076)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, ptest_auto: 0, outside_on: 1 });
  const PA = '00000000-0000-0000-0000-0000000060a1', PB = '00000000-0000-0000-0000-0000000060b1', ADMIN = '00000000-0000-0000-0000-0000000060ad',
    W = '00000000-0000-0000-0000-0000000060f0';
  for (const id of [PA, PB, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 60', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 60', 0.15, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6076')`, [W]);
  // A flies Hyderabad to Guwahati, Kochi, Dubai and Singapore and sells connections on all four: the six pairs between
  // those four cities can be made through Hyderabad, five of them flown nonstop by nobody. B flies Guwahati to Kochi nonstop (so that pair has a nonstop
  // AND a connection) and Guwahati to Hyderabad once a week (a small flight beside A's five a week).
  await as(PA);
  const A = await one(`select public.found_airline('test6076', 'Hub Air', 'HB', 'HYD')`);
  const R = {};
  for (const d of ['GAU', 'COK', 'DXB', 'SIN']) R[d] = await one(`select public.open_route($1, 'HYD', $2)`, [A, d]);
  const acA = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [A])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 5)`, [A, acA[0], R.GAU]);
  await q(`select public.set_rotation($1, $2, $3, 5)`, [A, acA[0], R.COK]);
  await q(`select public.set_rotation($1, $2, $3, 2)`, [A, acA[1] ?? acA[0], R.DXB]);
  await q(`select public.set_rotation($1, $2, $3, 2)`, [A, acA[1] ?? acA[0], R.SIN]);
  for (const d of Object.keys(R)) await q(`select public.set_network($1, $2, true)`, [A, R[d]]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(PB);
  const B = await one(`select public.found_airline('test6076', 'Rival Air', 'RV', 'GAU')`);
  const RB1 = await one(`select public.open_route($1, 'GAU', 'COK')`, [B]);
  const RB2 = await one(`select public.open_route($1, 'GAU', 'HYD')`, [B]);
  const acB = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [B])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 4)`, [B, acB[0], RB1]);
  await q(`select public.set_rotation($1, $2, $3, 1)`, [B, acB[1] ?? acB[0], RB2]);
  await q(`select public.set_pricing($1, 'autopilot')`, [B]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };
  await runTo(8);
  const now = await week();
  const n = (x) => Number(x);

  // ---------- rows ----------
  const cnt = (await q(`select
      (select count(*)::int from public.market_week_history where world_id = $1) as mk,
      (select count(distinct (a, b))::int from public.market_week_history where world_id = $1) as pairs,
      (select count(distinct sell_week)::int from public.market_week_history where world_id = $1) as sells,
      (select count(*)::int from public.world_week_history where world_id = $1) as wd,
      (select count(*)::int from public.connection_week_history c join public.airlines al on al.id = c.airline_id where al.world_id = $1) as cx,
      (select count(distinct (c.a, c.b, c.hub))::int from public.connection_week_history c join public.airlines al on al.id = c.airline_id where al.world_id = $1) as journeys,
      (select count(*)::int from public.market_week_history where world_id = $1 and routes = 0) as conly,
      (select count(*)::int from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1) as rt`, [W]))[0];
  ok('every week of selling leaves a row per city pair and flight week on sale, per connection sold, and per flight week for the world',
    cnt.sells >= 6 && cnt.pairs === 10 && cnt.mk === 10 * cnt.wd && cnt.wd >= cnt.sells * 50 && cnt.wd <= cnt.sells * 53 && cnt.journeys === 6 && cnt.cx > 6 * 6 * 20 && cnt.conly === 5 * cnt.wd,
    JSON.stringify(cnt));

  // ---------- routes against city pairs ----------
  const ns = (await q(`
    with rt as (
      select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, h.week, h.sell_week,
             sum(h.b_bs + h.b_bf + h.b_bb)::float8 as nb, sum(h.b_ls + h.b_lf)::float8 as nl, sum(h.b_us + h.b_uf)::float8 as nu,
             sum(h.rev_e - h.rev_cx + h.rev_b)::float8 as rev, count(*)::int as routes, sum(h.seats_e + h.seats_b)::float8 as seats
        from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1 group by 1, 2, 3, 4)
    select count(*)::int as groups, count(m.a)::int as found,
           (select count(*)::int from public.market_week_history x where x.world_id = $1 and x.routes > 0) as with_routes,
           max(abs(rt.nb - m.ns_b) / greatest(1, rt.nb)) as db, max(abs(rt.nl - m.ns_l) / greatest(1, rt.nl)) as dl,
           max(abs(rt.nu - m.ns_u) / greatest(1, rt.nu)) as du, max(abs(rt.rev - m.rev_ns) / greatest(1, rt.rev)) as drev,
           bool_and(rt.routes = m.routes) as routes, max(abs(rt.seats - m.seats)) as dseats, sum(rt.nb + rt.nl + rt.nu) as booked
      from rt left join public.market_week_history m on m.world_id = $1 and m.a = rt.a and m.b = rt.b and m.week = rt.week and m.sell_week = rt.sell_week`, [W]))[0];
  ok('a city pair\'s nonstop travellers, by type, are its routes\' own rows added up, for every flight week and week of selling',
    ns.groups === ns.found && ns.groups === ns.with_routes && n(ns.booked) > 500 && n(ns.db) < 1e-4 && n(ns.dl) < 1e-4 && n(ns.du) < 1e-4,
    `${ns.groups} rows, ${Math.round(ns.booked)} travellers; largest gap ${[ns.db, ns.dl, ns.du].map((x) => n(x).toExponential(1)).join(', ')}`);
  ok('and so are its ticket money, its routes and its seats', n(ns.drev) < 1e-4 && ns.routes === true && n(ns.dseats) < 0.01, `${n(ns.drev).toExponential(1)} ${ns.routes} ${ns.dseats}`);

  // ---------- journeys against routes and city pairs ----------
  const lg = (await q(`
    with j as (
      select c.airline_id, least(v.far, c.hub) as x, greatest(v.far, c.hub) as y, c.week, c.sell_week,
             sum(c.bk_b)::float8 as b, sum(c.bk_l)::float8 as l, sum(c.bk_u)::float8 as u, sum(v.rev)::float8 as rev
        from public.connection_week_history c join public.airlines al on al.id = c.airline_id and al.world_id = $1
        cross join lateral (values (c.a, c.rev1), (c.b, c.rev2)) v(far, rev) group by 1, 2, 3, 4, 5)
    select count(*)::int as rows, count(j.x)::int as with_cx, sum(h.b_cb + h.b_cl + h.b_cu) as on_routes,
           max(abs(h.b_cb - coalesce(j.b, 0))) as db, max(abs(h.b_cl - coalesce(j.l, 0))) as dl, max(abs(h.b_cu - coalesce(j.u, 0))) as du,
           max(abs(h.rev_cx - coalesce(j.rev, 0)) / greatest(1, h.rev_cx)) as drev
      from public.route_week_history h join public.routes r on r.id = h.route_id and r.world_id = $1
      left join j on j.airline_id = r.airline_id and j.x = least(r.origin, r.dest) and j.y = greatest(r.origin, r.dest) and j.week = h.week and j.sell_week = h.sell_week`, [W]))[0];
  ok('a route\'s connecting travellers, by type, and their money are its journeys\' rows added up', lg.with_cx > 100 && n(lg.on_routes) > 20
    && n(lg.db) < 1e-3 && n(lg.dl) < 1e-3 && n(lg.du) < 1e-3 && n(lg.drev) < 1e-4, JSON.stringify(lg));
  const jm = (await q(`
    with j as (
      select c.a, c.b, c.week, c.sell_week, sum(c.bk_b)::float8 as kb, sum(c.bk_l)::float8 as kl, sum(c.bk_u)::float8 as ku,
             sum(c.ask_b)::float8 as ab, sum(c.ask_l)::float8 as al_, sum(c.ask_u)::float8 as au, sum(c.rev1 + c.rev2)::float8 as rev,
             min(c.fare) as fare, min(c.pair_fare) as pfare
        from public.connection_week_history c join public.airlines al on al.id = c.airline_id and al.world_id = $1 group by 1, 2, 3, 4)
    select count(*)::int as rows, count(j.a)::int as with_cx,
           max(abs(m.cx_b - coalesce(j.kb, 0))) as db, max(abs(m.cx_l - coalesce(j.kl, 0))) as dl, max(abs(m.cx_u - coalesce(j.ku, 0))) as du,
           max(abs(m.rev_cx - coalesce(j.rev, 0)) / greatest(1, m.rev_cx)) as drev,
           -- counted on top: six sevenths of those who chose a connection, only where a nonstop sells day by day
           max(abs(m.extra_b - case when m.routes > 0 and m.week - m.sell_week < 16 then 6.0 / 7 * coalesce(j.ab, 0) else 0 end)) as dxb,
           max(abs(m.extra_l - case when m.routes > 0 and m.week - m.sell_week < 16 then 6.0 / 7 * coalesce(j.al_, 0) else 0 end)) as dxl,
           max(abs(m.extra_u - case when m.routes > 0 and m.week - m.sell_week < 16 then 6.0 / 7 * coalesce(j.au, 0) else 0 end)) as dxu,
           sum(m.extra_b + m.extra_l + m.extra_u) as extra, sum(case when m.routes = 0 or m.week - m.sell_week >= 16 then m.extra_b + m.extra_l + m.extra_u else 0 end) as extra_far,
           bool_and(j.fare is null or (j.fare <= j.pfare and j.fare >= 0.49 * j.pfare)) as fares
      from public.market_week_history m
      left join j on j.a = m.a and j.b = m.b and j.week = m.week and j.sell_week = m.sell_week
     where m.world_id = $1`, [W]))[0];
  ok('a city pair\'s connecting travellers and their money are its journeys\' rows added up; a connection\'s fare sits under the pair\'s own',
    jm.with_cx > 100 && n(jm.db) < 1e-3 && n(jm.dl) < 1e-3 && n(jm.du) < 1e-3 && n(jm.drev) < 1e-4 && jm.fares === true, JSON.stringify(jm));
  ok('travellers counted on top are six sevenths of those who chose a connection where a nonstop sells day by day, and none elsewhere',
    n(jm.dxb) < 1e-3 && n(jm.dxl) < 1e-3 && n(jm.dxu) < 1e-3 && n(jm.extra) > 1 && n(jm.extra_far) === 0, `${n(jm.extra).toFixed(1)} on top; ${jm.extra_far} outside the near weeks`);
  const run = (await q(`
    select count(*)::int as rows, max(abs(t.bk - (cw.bk_b + cw.bk_l + cw.bk_u)) / greatest(1, t.bk)) as d, sum(t.bk) as bk, sum(t.ask) as ask, max(t.sells) as sells
      from (select c.airline_id, c.a, c.b, c.hub, c.week, sum(c.bk_b + c.bk_l + c.bk_u)::float8 as bk, sum(c.ask_b + c.ask_l + c.ask_u)::float8 as ask, count(*)::int as sells
              from public.connection_week_history c join public.airlines al on al.id = c.airline_id and al.world_id = $1 group by 1, 2, 3, 4, 5) t
      join public.connection_weeks cw on cw.world_id = $1 and cw.airline_id = t.airline_id and cw.a = t.a and cw.b = t.b and cw.hub = t.hub and cw.week = t.week`, [W]))[0];
  ok('a connection\'s weeks of selling add up to its running total (its booking curve); those who chose it are never fewer than those seated',
    run.rows > 60 && n(run.d) < 1e-4 && n(run.bk) > 20 && n(run.ask) >= n(run.bk) - 1e-6 && run.sells >= 6, JSON.stringify(run));

  // ---------- everyone who looked ----------
  const ev = (await q(`
    select count(*)::int as rows,
           max(abs(look_b + extra_b - (ns_b + cx_b + out_b + none_b + away_b)) / greatest(1, look_b)) as db,
           max(abs(look_l + extra_l - (ns_l + cx_l + out_l + none_l + away_l)) / greatest(1, look_l)) as dl,
           max(abs(look_u + extra_u - (ns_u + cx_u + out_u + none_u + away_u)) / greatest(1, look_u)) as du,
           min(least(ns_b, ns_l, ns_u, cx_b, cx_l, cx_u, out_b, out_l, out_u, none_b, none_l, none_u, extra_b, extra_l, extra_u)) as lowest,
           min(least(away_b, away_l, away_u)) as away_low,
           sum(look_b + look_l + look_u) as look, sum(ns_b + ns_l + ns_u) as ns, sum(cx_b + cx_l + cx_u) as cx, sum(out_b + out_l + out_u) as out_,
           sum(none_b + none_l + none_u) as none_, sum(away_b + away_l + away_u) as away
      from public.market_week_history where world_id = $1`, [W]))[0];
  ok('for every city pair, flight week and week of selling: those who looked (and those counted on top) = booked a nonstop + booked a connection + flew with an airline outside the world + booked nothing + found no seat, type by type',
    n(ev.db) < 2e-4 && n(ev.dl) < 2e-4 && n(ev.du) < 2e-4 && n(ev.lowest) >= 0 && n(ev.away_low) > -1e-3,
    `${ev.rows} rows; largest gap ${[ev.db, ev.dl, ev.du].map((x) => n(x).toExponential(1)).join(', ')}; lowest ${ev.lowest}, ${ev.away_low}`);
  ok('each of the five ends happens in this world', n(ev.ns) > 500 && n(ev.cx) > 20 && n(ev.out_) > 1 && n(ev.none_) > 100 && n(ev.away) > 1,
    `looked ${Math.round(ev.look)}: nonstop ${Math.round(ev.ns)}, connection ${Math.round(ev.cx)}, outside ${n(ev.out_).toFixed(1)}, nothing ${Math.round(ev.none_)}, no seat ${n(ev.away).toFixed(1)}`);
  const by = async (a, b) => (await q(`select sum(look_b + look_l + look_u) as look, sum(ns_b + ns_l + ns_u) as ns, sum(cx_b + cx_l + cx_u) as cx, sum(out_b + out_l + out_u) as out_,
      sum(none_b + none_l + none_u) as none_, sum(away_b + away_l + away_u) as away, sum(extra_b + extra_l + extra_u) as extra, max(routes) as routes, min(fare_low) as fare
    from public.market_week_history where world_id = $1 and a = $2 and b = $3`, [W, a, b]))[0];
  const far = await by('DXB', 'SIN'), mix = await by('COK', 'GAU'), full = await by('GAU', 'HYD');
  ok('Dubai to Singapore, joined only through Hyderabad: no nonstop and nothing counted on top; some connect, some take an airline outside the world, the rest book nothing',
    far.routes === 0 && n(far.ns) === 0 && n(far.extra) === 0 && n(far.cx) > 0 && n(far.out_) > 0 && n(far.none_) > 0 && far.fare === null, JSON.stringify(far));
  ok('Kochi to Guwahati, a nonstop and a connection: both sell, and the connection\'s travellers inside 16 weeks are counted on top',
    mix.routes === 1 && n(mix.ns) > 0 && n(mix.cx) > 0 && n(mix.extra) > 0 && n(mix.out_) === 0 && mix.fare > 0, JSON.stringify(mix));
  ok('Guwahati to Hyderabad, five flights a week beside a weekly one: two routes on the pair', full.routes === 2 && n(full.ns) > 0, JSON.stringify(full));

  // ---------- city pairs against the world ----------
  const wd = (await q(`
    select count(*)::int as rows, bool_and(w.pairs = m.pairs and w.routes = m.routes) as counts,
           max(abs(w.look_b + w.look_l + w.look_u - m.look) / greatest(1, m.look)) as dlook, max(abs(w.ns_b + w.ns_l + w.ns_u - m.ns) / greatest(1, m.ns)) as dns,
           max(abs(w.cx_b + w.cx_l + w.cx_u - m.cx) / greatest(1, m.cx)) as dcx, max(abs(w.none_b + w.none_l + w.none_u - m.none_) / greatest(1, m.none_)) as dnone,
           max(abs(w.out_b + w.out_l + w.out_u + w.away_b + w.away_l + w.away_u + w.extra_b + w.extra_l + w.extra_u - m.rest) / greatest(1, m.rest)) as drest,
           max(abs(w.rev_ns + w.rev_cx - m.rev) / greatest(1, m.rev)) as drev, max(abs(w.seats - m.seats)) as dseats
      from public.world_week_history w
      join (select week, sell_week, count(*)::int as pairs, sum(routes)::int as routes, sum(look_b + look_l + look_u)::float8 as look, sum(ns_b + ns_l + ns_u)::float8 as ns,
                   sum(cx_b + cx_l + cx_u)::float8 as cx, sum(none_b + none_l + none_u)::float8 as none_,
                   sum(out_b + out_l + out_u + away_b + away_l + away_u + extra_b + extra_l + extra_u)::float8 as rest, sum(rev_ns + rev_cx)::float8 as rev, sum(seats)::float8 as seats
              from public.market_week_history where world_id = $1 group by 1, 2) m on m.week = w.week and m.sell_week = w.sell_week
     where w.world_id = $1`, [W]))[0];
  ok('the world\'s row for a flight week and week of selling is its city pairs added up', wd.rows === cnt.wd && wd.counts === true
    && [wd.dlook, wd.dns, wd.dcx, wd.dnone, wd.drest, wd.drev].every((x) => n(x) < 1e-4) && n(wd.dseats) < 0.5, JSON.stringify(wd));

  // ---------- do the books add up? ----------
  await as(ADMIN);
  const bk = await one(`select public.admin_books($1)`, [W]);
  ok('the Admin screen\'s check: the latest week of selling, six lines, every one adds up', bk.sell_week === now && bk.lines.length === 6 && bk.lines.every((l) => l.ok === true)
    && bk.pairs === 10 && bk.looked > 0 && bk.booked > 0 && bk.counted_twice > 0 && bk.lines.every((l) => l.say.length > 10 && l.left > 0),
    bk.lines.map((l) => `${l.key} ${l.left}/${l.right}`).join(' | '));
  const bk2 = await one(`select public.admin_books($1, $2)`, [W, now - 3]);
  ok('any earlier week of selling can be asked for; a week with no rows gives no lines', bk2.sell_week === now - 3 && bk2.lines.every((l) => l.ok)
    && (await one(`select public.admin_books($1)`, ['00000000-0000-0000-0000-00000000dead'])).lines.length === 0);
  await as(null);
  await q(`update public.market_week_history set ns_l = ns_l + 25 where world_id = $1 and sell_week = $2 and a = 'GAU' and b = 'HYD' and week = $3`, [W, now, now + 2]);
  await as(ADMIN);
  const bad = await one(`select public.admin_books($1)`, [W]);
  ok('a figure that is 25 travellers out shows: the nonstop line, the world line and the everyone line no longer add up',
    ['nonstop', 'world', 'everyone'].every((k) => bad.lines.find((l) => l.key === k).ok === false) && bad.lines.find((l) => l.key === 'connect_routes').ok === true,
    bad.lines.map((l) => `${l.key} ${l.ok}`).join(' '));
  await as(null);
  await q(`update public.market_week_history set ns_l = ns_l - 25 where world_id = $1 and sell_week = $2 and a = 'GAU' and b = 'HYD' and week = $3`, [W, now, now + 2]);
  await as(PA);
  await fails('a player cannot run the check', `select public.admin_books('${W}')`, /Admins only/);

  // ---------- a quote writes nothing ----------
  const rows3 = async () => (await q(`select (select count(*) from public.market_week_history) + (select count(*) from public.world_week_history)
    + (select count(*) from public.connection_week_history) as n`))[0].n;
  await as(null);
  const before = await rows3();
  await as(PA);
  const lq = await one(`select public.lever_quote($1, $2, $3::int[], 20)`, [A, R.GAU, [now + 3]]);
  const cq = await one(`select public.connection_quote($1, $2)`, [A, R.GAU]);
  await as(null);
  ok('a quote sells forward and leaves no row behind', lq !== null && cq !== null && (await rows3()) === before, `${before} rows`);

  // ---------- recording never stops a world ----------
  await q(`alter table public.market_week_history add constraint tmp_fail check (look_b < 0) not valid`);
  await runTo(now + 1);
  const after = (await q(`select (select count(*)::int from public.market_week_history where world_id = $1 and sell_week = $2) as mk,
      (select count(*)::int from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week = $2) as rt,
      (select status from public.worlds where id = $1) as status`, [W, now + 1]))[0];
  ok('if the city pairs\' rows cannot be written, the week still plays and the routes\' rows are kept', after.mk === 0 && after.rt > 200 && after.status === 'running' && (await week()) === now + 1, JSON.stringify(after));
  await q(`alter table public.market_week_history drop constraint tmp_fail`);
  await runTo(now + 2);
  await as(ADMIN);
  const bk3 = await one(`select public.admin_books($1)`, [W]);
  ok('and the week after is written and adds up again', bk3.sell_week === now + 2 && bk3.lines.every((l) => l.ok), bk3.lines.map((l) => `${l.key} ${l.ok}`).join(' '));
  await as(null);

  // ---------- old rows move to files ----------
  const none = (await one(`select public.history_next2(100000)`)).filter((e) => e.world === W);
  ok('nothing is ready to move while every flight week is inside its time in the database', none.length === 0, JSON.stringify(none));
  await setp({ history_keep_weeks_pairs: 2 });
  const cur = await week();
  const next = (await one(`select public.history_next2(100000)`)).filter((e) => e.world === W);
  const mkN = next.filter((e) => e.kind === 'market'), cxN = next.filter((e) => e.kind === 'conn');
  ok('flown flight weeks past it are listed, oldest first, city pairs and connections apart', mkN.length >= 4 && cxN.length >= 4 && next.every((e) => e.week < cur - 2 && e.rows > 0)
    && next.map((e) => e.week).join() === [...next.map((e) => e.week)].sort((x, y) => x - y).join(), JSON.stringify(next.slice(0, 4)));
  const wk = mkN[0].week;
  const tk = await one(`select public.history_take2('market', $1, $2)`, [W, wk]);
  const lines = tk.csv.trim().split('\n');
  ok('a city pair file: a heading and a line per row, the pair first, no world id', tk.rows === mkN[0].rows && lines.length === tk.rows + 1
    && lines[0].startsWith('a,b,week,sell_week,look_b,look_l,look_u,ns_b') && lines[0].endsWith('rev_ns,rev_cx') && !tk.csv.includes(W)
    && lines[1].split(',').length === lines[0].split(',').length && /^[A-Z]{3},[A-Z]{3},\d+,\d+,/.test(lines[1]), lines.slice(0, 2).join(' / ').slice(0, 200));
  const tc = await one(`select public.history_take2('conn', $1, $2)`, [W, cxN[0].week]);
  const cl = tc.csv.trim().split('\n');
  ok('a connection file: the airline\'s code first, then the pair, the airport changed at and the figures', tc.rows === cxN[0].rows && cl.length === tc.rows + 1
    && cl[0] === 'airline,a,b,hub,week,sell_week,ask_b,ask_l,ask_u,bk_b,bk_l,bk_u,rev1,rev2,fare,pair_fare' && /^HB,[A-Z]{3},[A-Z]{3},HYD,\d+,\d+,/.test(cl[1]), cl.slice(0, 2).join(' / '));
  await fails('a kind that does not exist is refused', `select public.history_take2('tickets', '${W}', ${wk})`, /No such kind/);
  await fails('a count that differs from the database\'s removes nothing', `select public.history_done2('market', '${W}', ${wk}, ${tk.rows - 1}, 1000, 'x/y.csv.gz')`, /nothing was removed/);
  await fails('a week that is not old enough is refused', `select public.history_done2('market', '${W}', ${cur - 1}, 10, 1000, 'x/y.csv.gz')`, /not old enough/);
  await fails('a file without a size or a path is refused', `select public.history_done2('conn', '${W}', ${wk}, ${tk.rows}, 0, '')`, /is needed/);
  const mkBefore = Number(await one(`select count(*) from public.market_week_history where world_id = $1`, [W]));
  const dn = await one(`select public.history_done2('market', $1, $2, $3, 4321, $4)`, [W, wk, tk.rows, `${W}/market_week_${wk}.csv.gz`]);
  const dc = await one(`select public.history_done2('conn', $1, $2, $3, 1234, $4)`, [W, cxN[0].week, tc.rows, `${W}/conn_week_${cxN[0].week}.csv.gz`]);
  const files = await q(`select kind, week, rows, bytes from public.history_files where world_id = $1 order by kind`, [W]);
  ok('a stored file lets exactly its rows go and is recorded by kind', dn.removed === tk.rows && dc.removed === tc.rows
    && Number(await one(`select count(*) from public.market_week_history where world_id = $1`, [W])) === mkBefore - tk.rows
    && Number(await one(`select count(*) from public.market_week_history where world_id = $1 and week = $2`, [W, wk])) === 0
    && files.length === 2 && files[0].kind === 'conn' && files[1].kind === 'market' && files[1].rows === tk.rows && files[1].bytes === 4321, JSON.stringify(files));
  // a route file for the same flight week sits beside it
  await setp({ history_keep_weeks: 2 });
  const rtk = await one(`select public.history_take($1, $2)`, [W, wk]);
  await q(`select public.history_done($1, $2, $3, 999, $4)`, [W, wk, rtk.rows, `${W}/week_${wk}.csv.gz`]);
  ok('the routes\' own file for the same flight week is recorded beside it', (await q(`select kind from public.history_files where world_id = $1 and week = $2 order by kind`, [W, wk])).map((x) => x.kind).join()
    === (wk === cxN[0].week ? 'conn,market,route' : 'market,route'));
  await setp({ history_keep_weeks: 52, history_keep_weeks_pairs: 13 });
  await as(ADMIN);
  const st = await one(`select public.admin_storage()`);
  ok('the Storage card counts the new rows and the weeks they are kept', st.pairs_rows > 1000 && st.pairs_bytes > 100000 && st.pairs_keep_weeks === 13 && st.keep_weeks === 52 && st.files >= 3, JSON.stringify(st));
  await as(null);

  // ---------- who may read and run ----------
  const pol = async (tb) => (await q(`select policyname from pg_policies where schemaname = 'public' and tablename = $1 order by 1`, [tb])).map((x) => x.policyname).join();
  const noWrite = async (tb) => (await one(`select not has_table_privilege('authenticated', $1, 'insert') and not has_table_privilege('authenticated', $1, 'update')
    and not has_table_privilege('authenticated', $1, 'delete') and not has_table_privilege('anon', $1, 'select')`, [`public.${tb}`]));
  ok('an airline reads its own connections\' rows and admins all; a city pair\'s and the world\'s rows are for admins only; nobody writes',
    (await pol('connection_week_history')) === 'read_admin,read_own' && (await pol('market_week_history')) === 'read_admin' && (await pol('world_week_history')) === 'read_admin'
    && (await noWrite('connection_week_history')) && (await noWrite('market_week_history')) && (await noWrite('world_week_history')));
  const fnPriv = await q(`select f.proname, has_function_privilege('authenticated', f.oid, 'execute') as au, has_function_privilege('anon', f.oid, 'execute') as an,
      has_function_privilege('service_role', f.oid, 'execute') as sr
    from pg_proc f where (f.pronamespace = 'public'::regnamespace and f.proname in ('history_next2', 'history_take2', 'history_done2', 'admin_books'))
       or (f.pronamespace = 'game'::regnamespace and f.proname in ('rm_levels', 'history_line')) order by 1`);
  ok('only the server moves rows to files or writes them; a signed-in admin runs the check',
    fnPriv.length === 6 && fnPriv.every((f) => f.an === false && (f.proname === 'admin_books' ? f.au === true : f.au === false))
    && fnPriv.filter((f) => f.proname.startsWith('history_') && f.proname !== 'history_line').every((f) => f.sr === true), JSON.stringify(fnPriv));
  ok('the register and the consultant\'s list still miss nothing', (await one(`select count(*)::int from game.register_gaps()`)) === 0 && (await one(`select count(*)::int from game.lookup_gaps()`)) === 0);

  await setp({ sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
