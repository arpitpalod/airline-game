// The fare-by-fare record (migration 0082, spec 14.69): which fare sold how many seats, per route, flight week and
// week of selling; the two lines it adds to the books; the average fare paid on the chair's picture; the data bank's
// lines; old lines moving to files. No rule changes: the engine reads none of it.
export async function checks65(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('Which fare sold how many seats (0082)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 1, bot_skill: 1, ps_market_sd: 0, ptest_auto: 0, outside_on: 1 });
  const PA = '00000000-0000-0000-0000-0000000065a1', PB = '00000000-0000-0000-0000-0000000065b1', ADMIN = '00000000-0000-0000-0000-0000000065ad',
    W = '00000000-0000-0000-0000-0000000065f0';
  for (const id of [PA, PB, ADMIN]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 65', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 65', 0.15, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6582')`, [W]);
  // A flies Hyderabad to Guwahati, Kochi and Dubai on autopilot's fares and sells connections; B flies Guwahati to
  // Hyderabad and to Kochi and stays on the price list (one fare a route for the whole sale).
  await as(PA);
  const A = await one(`select public.found_airline('test6582', 'Step Air', 'SP', 'HYD')`);
  const R = {};
  for (const d of ['GAU', 'COK', 'DXB']) R[d] = await one(`select public.open_route($1, 'HYD', $2)`, [A, d]);
  const acA = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [A])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 5)`, [A, acA[0], R.GAU]);
  await q(`select public.set_rotation($1, $2, $3, 5)`, [A, acA[0], R.COK]);
  await q(`select public.set_rotation($1, $2, $3, 3)`, [A, acA[1] ?? acA[0], R.DXB]);
  for (const d of Object.keys(R)) await q(`select public.set_network($1, $2, true)`, [A, R[d]]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(PB);
  const B = await one(`select public.found_airline('test6582', 'List Air', 'LS', 'GAU')`);
  const RB1 = await one(`select public.open_route($1, 'GAU', 'HYD')`, [B]);
  const RB2 = await one(`select public.open_route($1, 'GAU', 'COK')`, [B]);
  const acB = (await q(`select id from public.aircraft where airline_id = $1 order by reg`, [B])).map((x) => x.id);
  await q(`select public.set_rotation($1, $2, $3, 3)`, [B, acB[0], RB1]);
  await q(`select public.set_rotation($1, $2, $3, 3)`, [B, acB[1] ?? acB[0], RB2]);
  await q(`select public.set_pricing($1, 'list')`, [B]);   // run.mjs founds airlines on autopilot's fares for the older checks
  await as(null);
  const listed = await one(`select pricing from public.airline_rm where airline_id = $1`, [B]);
  await q(`select public.admin_start_world($1)`, [W]);
  const week = async () => Number(await one(`select game.week_of(game_day) from public.worlds where id = $1`, [W]));
  const runTo = async (w) => { while (await week() < w) await q(`select game.run_day($1)`, [W]); };
  await runTo(8);
  const now = await week();
  const n = (x) => Number(x);

  // ---------- the lines against the week's own row ----------
  const cmp = (await q(`
    with f as (
      select f.route_id, f.week, f.sell_week, count(*)::int as lines, sum(f.steps)::int as steps, min(f.step)::int as first,
             sum(f.n_s + f.n_f)::float8 as eco, sum(f.n_f)::float8 as flexi, sum(f.n_b)::float8 as biz, sum(f.n_cx)::float8 as cx,
             sum(f.money)::float8 as money, sum(f.money_cx)::float8 as money_cx,
             sum((coalesce(f.fare_s, 0)::float8 * f.n_s + f.fare_f::float8 * f.n_f + coalesce(f.fare_b, 0)::float8 * f.n_b) * f.fxm)::float8 as priced,
             max(abs((coalesce(f.fare_s, 0)::float8 * f.n_s + f.fare_f::float8 * f.n_f + coalesce(f.fare_b, 0)::float8 * f.n_b) * f.fxm - f.money) / greatest(1, f.money)) as row_gap,
             count(distinct f.fare_s)::int as savers, bool_or(f.fare_s is null and f.n_s > 0) as closed_sold
        from public.route_week_fares f group by 1, 2, 3),
    h as (
      select h.route_id, h.week, h.sell_week, h.week - h.sell_week as out, r.airline_id,
             (h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as eco, (h.b_bf + h.b_lf + h.b_uf)::float8 as flexi, h.b_bb::float8 as biz,
             (h.b_cb + h.b_cl + h.b_cu)::float8 as cx, (h.rev_e - h.rev_cx + h.rev_b)::float8 as money, h.rev_cx::float8 as money_cx
        from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1)
    select count(*)::int as weeks, count(f.route_id)::int as with_lines, count(distinct h.sell_week)::int as sells,
           count(*) filter (where f.route_id is null and h.eco + h.biz + h.cx >= 1e-6)::int as missing,
           max(abs(f.eco - h.eco) / greatest(1, h.eco)) as d_eco, max(abs(f.flexi - h.flexi) / greatest(1, h.flexi)) as d_flexi,
           max(abs(f.biz - h.biz) / greatest(1, h.biz)) as d_biz, max(abs(f.cx - h.cx) / greatest(1, h.cx)) as d_cx,
           max(abs(f.money - h.money) / greatest(1, h.money)) as d_money, max(abs(f.money_cx - h.money_cx) / greatest(1, h.money_cx)) as d_money_cx,
           max(abs(f.priced - h.money) / greatest(1, h.money)) as d_priced, max(f.row_gap) as row_gap,
           bool_or(f.closed_sold) as closed_sold,
           max(f.lines) filter (where h.out >= 16) as far_lines, max(f.steps) filter (where h.out >= 16) as far_steps, max(f.first) filter (where h.out >= 16) as far_first,
           max(f.steps) filter (where h.out < 16) as near_steps, max(f.lines) filter (where h.out < 16 and h.airline_id = $2) as near_lines_a,
           max(f.savers) filter (where h.out < 16 and h.airline_id = $2) as near_savers_a,
           max(f.lines) filter (where h.out < 16 and h.airline_id = $3) as near_lines_b,
           sum(f.cx) as cx_all, sum(f.biz) as biz_all
      from h left join f on f.route_id = h.route_id and f.week = h.week and f.sell_week = h.sell_week`, [W, A, B]))[0];
  const orphans = await one(`select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id
    where r.world_id = $1 and not exists (select 1 from public.route_week_history h where h.route_id = f.route_id and h.week = f.week and h.sell_week = f.sell_week)`, [W]);
  ok('every week of selling that sold something has its fare lines, and no line stands without its week',
    cmp.sells >= 6 && cmp.with_lines > 1000 && cmp.missing === 0 && orphans === 0, `${cmp.with_lines} of ${cmp.weeks} weeks of selling with lines, ${cmp.missing} missing, ${orphans} orphans`);
  ok('the seats on the lines are the week\'s bookings: economy, Flexi, the business cabin and connecting travellers',
    [cmp.d_eco, cmp.d_flexi, cmp.d_biz, cmp.d_cx].every((x) => n(x) < 1e-4) && n(cmp.cx_all) > 0,
    `largest gaps ${[cmp.d_eco, cmp.d_flexi, cmp.d_biz, cmp.d_cx].map((x) => n(x).toExponential(1)).join(' ')}; ${Math.round(n(cmp.cx_all))} connecting, ${Math.round(n(cmp.biz_all))} business`);
  ok('the money on the lines is the week\'s ticket money, and each line\'s fares times its seats is its money',
    [cmp.d_money, cmp.d_money_cx, cmp.d_priced, cmp.row_gap].every((x) => n(x) < 1e-4) && cmp.closed_sold === false,
    `largest gaps ${[cmp.d_money, cmp.d_money_cx, cmp.d_priced, cmp.row_gap].map((x) => n(x).toExponential(1)).join(' ')}`);
  ok('a flight week 16 weeks or more out sells in one step: one line; a nearer one in seven steps', cmp.far_lines === 1 && cmp.far_steps === 1 && cmp.far_first === 1 && cmp.near_steps === 7,
    JSON.stringify({ far_lines: cmp.far_lines, far_steps: cmp.far_steps, near_steps: cmp.near_steps }));
  ok('on autopilot the fare moves inside a week of selling (several lines at different Saver fares); on the price list it does not (steps at one fare are one line)',
    listed === 'list' && cmp.near_lines_a >= 4 && cmp.near_savers_a >= 3 && cmp.near_lines_b <= 2,
    `autopilot: up to ${cmp.near_lines_a} lines and ${cmp.near_savers_a} Saver fares in a week; price list: up to ${cmp.near_lines_b}`);
  // an example for the eye: the week of selling with the most lines on one of A's routes
  const eg = (await q(`select r.origin, r.dest, f.week, f.sell_week, count(*)::int as lines from public.route_week_fares f join public.routes r on r.id = f.route_id
    where r.airline_id = $1 group by r.origin, r.dest, f.route_id, f.week, f.sell_week order by 5 desc, f.sell_week desc, f.week limit 1`, [A]))[0];
  const egl = await q(`select f.step, f.steps, round(f.fare_s::numeric) as saver, round(f.n_s::numeric, 1) as n_s, round(f.fare_f::numeric) as flexi, round(f.n_f::numeric, 1) as n_f,
      round(f.n_cx::numeric, 1) as n_cx, round((f.money + f.money_cx)::numeric) as money
    from public.route_week_fares f join public.routes r on r.id = f.route_id
   where r.airline_id = $1 and r.origin = $2 and r.dest = $3 and f.week = $4 and f.sell_week = $5 order by f.step`, [A, eg.origin, eg.dest, eg.week, eg.sell_week]);
  console.log(`    ${eg.origin}-${eg.dest}, flight week ${eg.week}, sold in week ${eg.sell_week}: ` + egl.map((x) => `[${x.steps} step${x.steps > 1 ? 's' : ''}] Saver ${x.saver ?? 'closed'} x ${x.n_s}, Flexi ${x.flexi} x ${x.n_f}, connecting ${x.n_cx}, money ${x.money}`).join(' | '));
  ok('the working table is gone when the week of selling is done', (await one(`select to_regclass('pg_temp._fs') is null`)) === true);

  // ---------- the books ----------
  await as(ADMIN);
  const bk = await one(`select public.admin_books($1)`, [W]);
  const line = (b, k) => b.lines.find((l) => l.key === k);
  ok('the books get two lines: the seats sold fare by fare against the routes\' bookings, and each fare times its seats against the ticket money',
    bk.sell_week === now && bk.lines.length === 8 && bk.lines.every((l) => l.ok === true) && line(bk, 'fare_seats').left > 0 && line(bk, 'fare_money').left > 0,
    bk.lines.slice(6).map((l) => `${l.key} ${l.left}/${l.right}`).join(' | '));
  await as(null);
  const pick = (await q(`select f.route_id, f.week, f.step, f.fare_f, f.n_f from public.route_week_fares f
    where f.route_id = $1 and f.sell_week = $2 and f.n_f > 1 order by f.n_f desc limit 1`, [R.GAU, now]))[0];
  await q(`update public.route_week_fares set fare_f = fare_f * 3 where route_id = $1 and week = $2 and sell_week = $3 and step = $4`, [pick.route_id, pick.week, now, pick.step]);
  await as(ADMIN);
  const bad1 = await one(`select public.admin_books($1)`, [W]);
  await as(null);
  await q(`update public.route_week_fares set fare_f = $5 where route_id = $1 and week = $2 and sell_week = $3 and step = $4`, [pick.route_id, pick.week, now, pick.step, pick.fare_f]);
  await q(`update public.route_week_fares set n_f = n_f + 4000 where route_id = $1 and week = $2 and sell_week = $3 and step = $4`, [pick.route_id, pick.week, now, pick.step]);
  await as(ADMIN);
  const bad2 = await one(`select public.admin_books($1)`, [W]);
  await as(null);
  await q(`update public.route_week_fares set n_f = $5 where route_id = $1 and week = $2 and sell_week = $3 and step = $4`, [pick.route_id, pick.week, now, pick.step, pick.n_f]);
  ok('a fare that is wrong shows on the money line only; seats that are wrong show on both',
    line(bad1, 'fare_money').ok === false && line(bad1, 'fare_seats').ok === true && line(bad2, 'fare_seats').ok === false && line(bad2, 'fare_money').ok === false,
    `${line(bad1, 'fare_money').left}/${line(bad1, 'fare_money').right}, ${line(bad2, 'fare_seats').left}/${line(bad2, 'fare_seats').right}`);
  await q(`create temp table _keep65 as select f.* from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.sell_week = $2`, [W, now - 3]);
  await q(`delete from public.route_week_fares f using public.routes r where r.id = f.route_id and r.world_id = $1 and f.sell_week = $2`, [W, now - 3]);
  await as(ADMIN);
  const old = await one(`select public.admin_books($1, $2)`, [W, now - 3]);
  const good = await one(`select public.admin_books($1)`, [W]);
  await as(null);
  await q(`insert into public.route_week_fares select * from _keep65`);
  await q(`drop table _keep65`);
  ok('a week of selling with no fare lines (sold before 0082) keeps its six lines; put right, the latest week adds up again',
    old.lines.length === 6 && old.lines.every((l) => l.ok) && good.lines.length === 8 && good.lines.every((l) => l.ok));

  // ---------- who may read and write ----------
  const priv = (await q(`select has_table_privilege('authenticated', 'public.route_week_fares', 'select') as au_sel, has_table_privilege('authenticated', 'public.route_week_fares', 'insert') as au_ins,
      has_table_privilege('anon', 'public.route_week_fares', 'select') as an_sel,
      (select string_agg(policyname, ',' order by policyname) from pg_policies where schemaname = 'public' and tablename = 'route_week_fares') as pol,
      (select relrowsecurity from pg_class where oid = 'public.route_week_fares'::regclass) as rls,
      (select bool_or(has_function_privilege('authenticated', f.oid, 'execute') or has_function_privilege('anon', f.oid, 'execute'))
         from pg_proc f where f.pronamespace = 'game'::regnamespace and f.proname in ('rm_fares_note', 'rm_fares_write')) as fn_open`))[0];
  ok('an airline reads its own lines and an admin all of them; nobody signed in writes them or runs the recorder',
    priv.au_sel === true && priv.au_ins === false && priv.an_sel === false && priv.pol === 'read_admin,read_own' && priv.rls === true && priv.fn_open === false, JSON.stringify(priv));

  // ---------- a quote writes nothing; outside a week of selling the recorder does nothing ----------
  const cntF = async () => Number(await one(`select count(*) from public.route_week_fares`));
  const before = await cntF();
  await as(PA);
  const lq = await one(`select public.lever_quote($1, $2, $3::int[], 20)`, [A, R.GAU, [now + 3]]);
  const cq = await one(`select public.connection_quote($1, $2)`, [A, R.GAU]);
  await as(null);
  await q(`select game.rm_fares_note(3)`);
  await q(`select game.rm_fares_write($1, 999)`, [W]);
  ok('a quote sells forward and leaves no line behind, and the recorder does nothing outside a week of selling', lq !== null && cq !== null && (await cntF()) === before, `${before} lines`);

  // ---------- the average fare paid, on the chair's picture ----------
  await as(PA);
  const pic = await one(`select public.chair_picture($1, $2, $3::int[])`, [A, R.GAU, [now + 2, now + 3]]);
  await as(null);
  const want = await q(`select h.week - h.sell_week as n, sum((h.rev_e + h.rev_b)::float8) as money,
      sum((h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)::float8) as booked
    from public.route_week_history h where h.route_id = $1 and h.week = any ($2::int[]) group by 1 having count(*) = 2`, [R.GAU, [now + 2, now + 3]]);
  const byN = Object.fromEntries(want.map((x) => [x.n, x]));
  const sold = pic.filter((p) => p.booked >= 1);
  ok('the picture gives each week of selling its average fare paid: ticket money over travellers',
    pic.length === want.length && sold.length >= 5 && sold.every((p) => Math.abs(p.fare - byN[p.n].money / byN[p.n].booked) <= 1 && Math.abs(p.money - byN[p.n].money) <= 1 + 1e-5 * byN[p.n].money && Math.abs(p.booked - byN[p.n].booked) <= 0.06),
    `${sold.length} weeks; ${sold.slice(-2).map((p) => `${p.n} out: ${p.fare} = ${p.money} / ${p.booked}`).join('; ')}`);

  // ---------- the data bank shows the lines ----------
  const most = (await q(`select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, f.week, count(*)::int as lines
      from public.route_week_fares f join public.routes r on r.id = f.route_id
     where r.airline_id = $1 and f.sell_week = $2 group by 1, 2, 3 order by 4 desc, 3 limit 1`, [A, now]))[0];
  await as(ADMIN);
  const db = await one(`select public.data_bank($1, $2, $3, $4)`, [W, most.a, most.b, most.week]);
  await as(null);
  const air = db.airlines.find((x) => x.code === 'SP'), h0 = air?.history?.[0];
  const seatsOf = (f) => f.saver_seats + f.flexi_seats + f.business_seats + f.connecting;
  ok('the data bank gives an admin each week\'s lines: the fares, the seats at each and the money',
    !!h0 && Array.isArray(h0.fares) && most.lines >= 2 && h0.fares.length === most.lines && h0.fares.every((f) => f.flexi > 0 && f.steps >= 1 && f.money >= 0)
    && Math.abs(h0.fares.reduce((s, f) => s + seatsOf(f), 0) - h0.booked) <= 0.5 && Math.abs(h0.fares.reduce((s, f) => s + f.money, 0) - h0.taken) <= h0.fares.length,
    h0 ? `${most.a}-${most.b} week ${most.week}: ${h0.fares.length} lines, ${h0.booked} booked, ${h0.taken} taken` : 'no history');

  // ---------- old lines move to files ----------
  await setp({ history_keep_weeks_fares: 3 });
  const next = (await one(`select public.history_next2(100000)`)).filter((x) => x.world === W && x.kind === 'fares');
  const wk0 = next[0]?.week;
  const have = wk0 == null ? 0 : await one(`select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.week = $2`, [W, wk0]);
  ok('a flight week\'s lines are ready to move once it flew history_keep_weeks_fares weeks ago', next.length >= 1 && next.every((x) => x.week < now - 3) && next[0].rows === have && have > 0,
    `${next.length} flight weeks ready, the first with ${have} lines`);
  const tk = await one(`select public.history_take2('fares', $1, $2)`, [W, wk0]);
  const lines = (tk.csv ?? '').trim().split('\n');
  ok('a file of lines: a heading and a line per row, the airline and the route first, no ids',
    tk.rows === have && lines.length === have + 1 && lines[0].startsWith('airline,origin,dest,week,sell_week,step,steps,fare_s,fare_f,fare_b,n_s,n_f,n_b,n_cx,money,money_cx,fxm')
    && /^(SP|LS),[A-Z]{3},[A-Z]{3},\d+,\d+,\d,\d,/.test(lines[1]) && !/[0-9a-f]{8}-[0-9a-f]{4}/.test(tk.csv), lines[1]);
  await fails('a file with the wrong number of rows removes nothing', `select public.history_done2('fares', '${W}', ${wk0}, ${have + 1}, 100, 'x/fares.csv.gz')`, /nothing was removed/);
  await fails('a flight week that is not old enough stays', `select public.history_done2('fares', '${W}', ${now}, 5, 100, 'x/fares.csv.gz')`, /not old enough/);
  const still = await one(`select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.week = $2`, [W, wk0]);
  const done = await one(`select public.history_done2('fares', $1, $2, $3, 100, $4)`, [W, wk0, have, `${W}/fares_week_${wk0}.csv.gz`]);
  const left = await one(`select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.week = $2`, [W, wk0]);
  const file = (await q(`select kind, rows from public.history_files where world_id = $1 and week = $2 and kind = 'fares'`, [W, wk0]))[0];
  ok('once the file is written exactly those lines leave the database and the file is on record', still === have && done.removed === have && left === 0 && file?.rows === have);
  await setp({ history_keep_weeks_fares: 13 });
  await as(ADMIN);
  const st = await one(`select public.admin_storage()`);
  await as(null);
  ok('the Storage card counts the lines', st.fares_rows === (await cntF()) && st.fares_bytes > 0 && st.fares_keep_weeks === 13, `${st.fares_rows} lines, ${st.fares_bytes} bytes`);

  // ---------- recording never stops a world ----------
  await q(`alter table public.route_week_fares add constraint tmp_fail65 check (n_s < 0) not valid`);
  await runTo(now + 1);
  const after = (await q(`select (select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.sell_week = $2) as fares,
      (select count(*)::int from public.route_week_history h join public.routes r on r.id = h.route_id where r.world_id = $1 and h.sell_week = $2) as rt,
      (select status from public.worlds where id = $1) as status`, [W, now + 1]))[0];
  ok('if the lines cannot be written, the week still plays and the routes\' rows are kept', after.fares === 0 && after.rt > 200 && after.status === 'running' && (await week()) === now + 1, JSON.stringify(after));
  await q(`alter table public.route_week_fares drop constraint tmp_fail65`);
  await runTo(now + 2);
  const back = await one(`select count(*)::int from public.route_week_fares f join public.routes r on r.id = f.route_id where r.world_id = $1 and f.sell_week = $2`, [W, now + 2]);
  ok('and the week after, the lines are written again', back > 200, `${back} lines`);
  ok('the register and the consultant\'s list still miss nothing', (await one(`select count(*)::int from game.register_gaps()`)) === 0 && (await one(`select count(*)::int from game.lookup_gaps()`)) === 0);

  await setp({ sale_weeks: 26 });
  await q(`update public.worlds set status = 'ended' where id = $1`, [W]);
}
