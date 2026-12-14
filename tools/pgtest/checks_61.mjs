// The consultant's brief and the AI bill (migration 0078, spec 25.6; consultant firms, step 1 of 5): one look-up with
// the sums done by the database, checked against the longer look-ups it replaces; and the admins' AI bill, checked
// against a trace whose tokens are known.
export async function checks61(t) {
  const { db, q, one, ok, as } = t;
  await as(null);
  console.log('The consultant\'s brief and the AI bill (0078)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const err = async (sql, args) => { try { await q(sql, args); return ''; } catch (e) { return String(e.message); } };

  // ---------- a world with an admin flying two aircraft on two routes ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await q(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day',
    'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult', 'gems_on')`);
  await setp({ sale_weeks: 52, autopilot_skill: 0.84, bot_skill: 0.87, ps_market_sd: 0.5, ptest_auto: 1 });
  const P = '00000000-0000-0000-0000-0000000061a1', P2 = '00000000-0000-0000-0000-0000000061b1', W = '00000000-0000-0000-0000-0000000061f0';
  await q(`insert into auth.users (id) values ($1), ($2) on conflict do nothing`, [P, P2]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Brief admin', true), ($2, 'Brief player', false)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [P, P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 61', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6177')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test6177', 'Brief Air', 'QR', 'DEL')`);
  const ref = async (a, b) => Math.round(Number(await one(`select ref_fare from public.markets where a = least($1, $2) and b = greatest($1, $2)`, [a, b])));
  const R1 = await one(`select public.open_route($1, 'DEL', 'BOM', ${await ref('DEL', 'BOM')})`, [A]);
  const R2 = await one(`select public.open_route($1, 'DEL', 'BLR', ${await ref('DEL', 'BLR')})`, [A]);
  const ac1 = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [A]);
  await q(`select public.set_rotation($1, $2, $3, 14)`, [A, ac1, R1]);
  await q(`select public.set_pricing($1, 'autopilot')`, [A]);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  await as(P);
  const pool = await one(`select id from public.aircraft where world_id = $1 and status = 'pool' and seats_econ + seats_biz between 150 and 200 order by built_day desc limit 1`, [W]);
  await q(`select public.lease_aircraft($1, $2, 'DEL')`, [A, pool]);
  await as(null);
  await q(`update public.aircraft set status = 'active', available_day = (select game_day from public.worlds where id = $2) where id = $1`, [pool, W]);
  await as(P);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [A, pool, R2]);
  await as(P2);
  const B = await one(`select public.found_airline('test6177', 'Other Air', 'QS', 'BOM')`);
  const RB = await one(`select public.open_route($1, 'BOM', 'DEL', ${await ref('DEL', 'BOM')})`, [B]);
  const acB = await one(`select id from public.aircraft where airline_id = $1 order by reg limit 1`, [B]);
  await q(`select public.set_rotation($1, $2, $3, 7)`, [B, acB, RB]);
  await as(null);
  for (let i = 0; i < 42; i++) await q(`select game.run_day($1)`, [W]);

  // ---------- the list ----------
  const list = await one(`select public.lookup_list(true)`);
  const gaps = Number(await one(`select count(*) from game.lookup_gaps()`));
  ok('the brief is first on the consultant\'s list, for the game and the door alike, and the list has no gaps',
    list[0]?.name === 'brief' && list[0].kind === 'data' && (await one(`select public.lookup_list(false)`))[0]?.name === 'brief' && gaps === 0,
    `${list.map((l) => l.name).join(', ')} · gaps ${gaps}`);
  const pr = await one(`select jsonb_object_agg(key, reads) from public.consultant_prompts`);
  const door = await one(`select value from game.settings where key = 'door_brief'`);
  ok('every ready question reads the brief first, then actions, and the door tells its consultant to start there',
    Object.values(pr).every((r) => r[0] === 'brief' && r[1] === 'actions') && /Start with the look-ups brief and actions/.test(door), JSON.stringify(pr));
  const pb = await one(`select body from public.consultant_playbook where active order by version desc limit 1`);
  const topics = await one(`select jsonb_agg(n order by n) from game.consultant_topics()`);
  ok('playbook version 13 has a section on the brief, served as topic 18', /## 18\. The brief: start here/.test(pb) && topics.includes(18)
    && Number(await one(`select max(version) from public.consultant_playbook`)) === 13, `topics ${JSON.stringify(topics)}`);

  // ---------- the brief against the look-ups it replaces ----------
  await as(P);
  const pass = (await one(`select public.admin_pass_create($1, 'brief test')`, [A])).pass_id;
  await as(null);
  // the industry's middle airline, as game.ops_benchmarks would write it with more airlines in the world
  await q(`insert into public.cost_benchmarks (world_id, line, week, airlines, median_inr_ask)
           select $1, l, (select (game_day - 1) / 7 + 1 from public.worlds where id = $1), 5, v
             from (values ('fuel', 1.6), ('aircraft', 0.95), ('maintenance', 0.7), ('crew', 0.25), ('airports', 0.3), ('sales', 0.23), ('office', 0.19)) x(l, v)
           on conflict (world_id, line) do update set median_inr_ask = excluded.median_inr_ask, week = excluded.week`, [W]);
  const data = (name, args = {}) => one(`select public.consultant_data($1, $2, $3)`, [pass, name, args]);
  const b = await data('brief');
  const ov = await data('overview'), routes = await data('routes'), fleet = await data('fleet'), sell = await data('selling'),
    ops = await data('ops_preview'), acts = await data('actions');
  const l28 = ov.last_28_days;
  const rev = l28.revenue_tickets + l28.revenue_extras;
  ok('money: free cash is cash less the ticket money for flights not yet flown, as overview has them',
    b.money.cash === ov.cash_inr && b.money.ticket_money_for_flights_not_yet_flown === ov.advance_sales_inr
    && b.money.free_cash === ov.cash_inr - ov.advance_sales_inr && b.money.debt === ov.debt_inr, JSON.stringify(b.money));
  ok('the last 28 days: revenue and result as overview counts them (within a rupee per line), RASK and on-time the same',
    Math.abs(b.last_28_days.revenue - rev) <= 2 && Math.abs(b.last_28_days.result - l28.operating_profit) <= 15
    && Math.abs(b.last_28_days.rask - l28.rask) < 0.002 && Math.abs(b.last_28_days.on_time_pct - 100 * ov.on_time) <= 0.11,
    `${b.last_28_days.revenue} vs ${rev} · ${b.last_28_days.result} vs ${l28.operating_profit}`);
  const lines = b.costs_vs_industry;
  const fuel = lines.find((x) => x.line === 'fuel'), ind = ov.cost_per_seat_km_vs_industry.fuel;
  const want = Math.round((ind.yours - ind.industry_median) * ov.ask_last_28_days);
  ok('each cost line against the industry comes as a per cent and as rupees over the last 28 days\' seat-km, dearest first',
    lines.length === 7 && fuel && Math.abs(fuel.extra_28d - want) <= Math.abs(want) * 0.01 + ov.ask_last_28_days * 0.0011
    && Math.sign(fuel.extra_28d) === Math.sign(fuel.vs_industry_pct || fuel.extra_28d)
    && lines.every((x, i) => i === 0 || lines[i - 1].extra_28d >= x.extra_28d), `${lines.map((x) => `${x.line} ${x.vs_industry_pct}% ${x.extra_28d}`).join(' · ')}`);
  const fl = fleet.filter((x) => x.status !== 'returned');
  const days = await one(`select jsonb_object_agg(aircraft_id, j) from (select aircraft_id, jsonb_build_object('cost', sum(aircraft_cost_inr),
      'days', count(distinct game_day), 'res', sum(revenue_inr - flying_cost_inr - aircraft_cost_inr)) j
      from public.aircraft_daily where airline_id = $1 and game_day > (select game_day from public.worlds where id = $2) - 28 group by 1) x`, [A, W]);
  const fee = Number((await one(`select public.price_quote($1, 'return', $2, null)`, [A, pool])).fee_inr);
  const bp = b.aircraft.find((x) => x.aircraft_id === pool);
  ok('every aircraft is in the brief with its cost a week and result over the same 28 days, and what giving it back costs',
    b.aircraft.length === fl.length && b.aircraft.every((x) => !days[x.aircraft_id] ? x.cost_week === undefined
      : Math.abs(x.cost_week - days[x.aircraft_id].cost / days[x.aircraft_id].days * 7) <= 1 && Math.abs(x.result_28d - days[x.aircraft_id].res) <= 1)
    && bp && bp.return_fee === fee && bp.holding === 'lease' && bp.flies[0] === 'DEL-BLR 7' && !('per_seat' in bp),
    JSON.stringify(b.aircraft.map((x) => [x.reg, x.holding, x.cost_week, x.result_28d, x.return_fee, x.held_until_week])));
  const r1 = b.routes.find((x) => x.route_id === R1), lr1 = routes.find((x) => x.route_id === R1), sr1 = sell.routes.find((x) => x.route_id === R1);
  const s1 = sr1.last_4_flown;
  ok('every open route, worst first, with its result as routes counts it and its last four flown weeks as selling has them',
    b.routes.length === routes.length && r1.result_28d === lr1.operating_result_28d
    && b.routes.every((x, i) => i === 0 || b.routes[i - 1].result_28d <= x.result_28d)
    && (s1?.could > 0 ? r1.earned_of_could_pct === Math.round(100 * s1.earned / s1.could)
                         && r1.lost_last_4_flown_weeks.forecast === Math.round(sr1.gap_by_cause.forecast) : true)
    && r1.route === 'DEL-BOM' && r1.rivals === 1 && !('_e' in r1) && !('_c' in r1),
    JSON.stringify(b.routes.map((x) => [x.route, x.result_28d, x.load_pct, x.earned_of_could_pct, x.autopilot?.band])));
  const cur = ops.styles.find((x) => x.key === ops.style), quick = ops.styles.find((x) => x.key !== ops.style);
  const qb = b.ops_choices.find((x) => x.choice === `operating style ${quick.key}`);
  ok('each other maintenance plan and operating style comes as a change in cost a week against the airline\'s own',
    b.ops_choices.length === ops.plans.length - 1 + ops.styles.length - 1 && qb
    && Math.abs(qb.change_in_cost_a_week - (quick.fuel_week + quick.delay_week + quick.other_week - cur.fuel_week - cur.delay_week - cur.other_week)) <= 1,
    JSON.stringify(b.ops_choices.map((x) => [x.choice, x.change_in_cost_a_week])));
  ok('flags are sentences with rupees in them: the 28 days\' result and where the routes\' money went',
    b.flags.length >= 2 && /The last 28 days (lost|made)/.test(b.flags[0]) && b.flags.some((x) => /In their last four flown weeks the routes earned/.test(x))
    && b.flags.every((x) => /₹/.test(x) || /^Full and turning/.test(x)), b.flags.join(' | '));
  await setp({ brief_aircraft_dear: 1.0001 });
  const b2 = await data('brief');
  const dear = [...b2.aircraft].filter((x) => x.cost_week).sort((p, r) => r.cost_week / r.seats - p.cost_week / p.seats)[0];
  ok('an aircraft dearer for each seat than the fleet\'s middle one by more than brief_aircraft_dear is flagged by name',
    b2.flags.some((x) => x.startsWith(`${dear.reg} (${dear.holding}) costs`)), b2.flags.filter((x) => /costs/.test(x)).join(' | '));
  await setp({ brief_aircraft_dear: 1.5 });
  const sizes = { brief: JSON.stringify(b).length, overview: JSON.stringify(ov).length, routes: JSON.stringify(routes).length,
    fleet: JSON.stringify(fleet).length, selling: JSON.stringify(sell).length, ops_preview: JSON.stringify(ops).length, actions: JSON.stringify(acts).length };
  const six = sizes.overview + sizes.routes + sizes.fleet + sizes.selling + sizes.ops_preview + sizes.actions;
  ok('the brief is less than half the five look-ups it stands for (actions is still read beside it)',
    sizes.brief < 0.5 * (six - sizes.actions), `${JSON.stringify(sizes)}; the six together ${six}`);
  t.briefSizes = sizes;
  console.log(`    sizes in characters: ${JSON.stringify(sizes)}`);

  // the brief answers in a read-only transaction, as the server runs a read-only function
  await q('begin read only');
  const ro = await err(`select public.consultant_data($1, 'brief', '{}')`, [pass]);
  await q('rollback');
  ok('the brief writes nothing: it answers inside a read-only transaction', ro === '', ro);

  // ---------- which hints touch a route ----------
  const area = await one(`select game.gem_area('AMD')`);
  const city = await one(`select city from public.airports where iata = 'DXB'`);
  const tc = (w, a, c) => one(`select game.hint_touches($1, $2, $3)`, [w, a, c]);
  ok('a hint touches a route when it names the area of one end, that area and the other end\'s city, or the other end\'s country',
    (await tc(area, 'DEL', 'AMD')) && !(await tc(area, 'DEL', 'BOM') && area !== (await one(`select game.gem_area('BOM')`)))
    && (await tc(`${area} and ${city}`, 'AMD', 'DXB')) && !(await tc(`${area} and ${city}`, 'AMD', 'DEL'))
    && (await tc(`${city} and its country`, 'DEL', 'AUH')) && !(await tc(`${city} and its country`, 'DEL', 'BOM')),
    `${area} · ${city}`);

  // ---------- the AI bill ----------
  // three turns: the first reads two look-ups (300 and 100 characters), the second one (200); the API's counts are known
    const rep = await one(`insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, status, tokens_in, tokens_cached, tokens_out, cost_usd)
    values ($1, $2, $3, 1, 0, 'claude-sonnet-5-5', 'done', 4600, 9000, 900, 0.0333) returning id`, [A, W, P]);
  const res = (name, n) => ({ name, chars: n, content: 'x'.repeat(n) });
  const tr = { fn_version: 6, turns: [
    { turn: 1, usage: { input_tokens: 50, cache_creation_input_tokens: 3000, cache_read_input_tokens: 0, output_tokens: 200 }, results: [res('brief', 300), res('actions', 100)] },
    { turn: 2, usage: { input_tokens: 0, cache_creation_input_tokens: 1000, cache_read_input_tokens: 3050, output_tokens: 300 }, results: [res('chair', 200)] },
    { turn: 3, usage: { input_tokens: 0, cache_creation_input_tokens: 700, cache_read_input_tokens: 4050, output_tokens: 400 } }] };
  await q(`select public.consultant_trace($1, $2)`, [rep, tr]);
  await q(`delete from public.door_log where pass_id = $1`, [pass]);
  await q(`insert into public.door_log (pass_id, airline_id, name, chars, ms) values ($1, $2, 'brief', 900, 10), ($1, $2, 'routes', 3000, 10)`, [pass, A]);
  await as(P2);
  const no = await err(`select public.admin_ai_bill(7)`);
  await as(P);
  await q('begin read only');
  const bill = await one(`select public.admin_ai_bill(7)`);
  await q('rollback');
  await as(null);
  const r = bill.reports.find((x) => x.tokens.fresh === 4600);
  const line = (w, n) => r.lines.find((x) => x.what === w && x.turn === n);
  const px = await one(`select jsonb_object_agg(key, num) from public.game_params where key like 'consultant_usd_mtok_%' or key = 'ai_inr_per_usd'`);
  // turn 2 brought 1000 new tokens, 200 of them the consultant's own writing sent back: 800 for 400 characters (2 a character);
  // turn 3 brought 700, 300 of them writing: 400 for chair's 200 characters
  ok('a look-up\'s tokens are the next turn\'s new tokens less the writing sent back, shared by characters',
    line('brief', 1)?.tokens === 600 && line('actions', 1)?.tokens === 200 && line('chair', 2)?.tokens === 400,
    JSON.stringify(r?.lines));
  // brief: written to the cache once (turn 2) and read from it in turn 3; chair: written in turn 3 and never read again
  const usd = (tok, rereads) => Math.round(tok * (px.consultant_usd_mtok_cache_write + px.consultant_usd_mtok_cache_read * rereads) / 1e6 * 1e4) / 1e4;
  ok('a look-up is paid at the cache-writing price once and at the cache-reading price in every later turn',
    Math.abs(line('brief', 1).usd - usd(600, 1)) < 1e-4 && Math.abs(line('chair', 2).usd - usd(400, 0)) < 1e-4
    && line('playbook and tools', 1)?.tokens === 3000 && line('the consultant\'s writing', 3)?.tokens === 400,
    `${line('brief', 1).usd} vs ${usd(600, 1)}`);
  ok('the ratio measured by the reports turns the door\'s characters into tokens, and each look-up has its average read',
    bill.ratio_measured === true && Math.abs(bill.tokens_a_char - 1200 / 600) < 1e-3
    && bill.door.find((x) => x.airline === 'QR')?.tokens_about === Math.round(3900 * bill.tokens_a_char)
    && bill.by_lookup.find((x) => x.name === 'brief')?.reads === 2 && bill.by_lookup.find((x) => x.name === 'brief')?.tokens === Math.round((600 + 900 * 2) / 2), JSON.stringify({ ratio: bill.tokens_a_char, door: bill.door, avg: bill.by_lookup }));
  ok('the month counts the reports\' cost against the budget, in dollars and rupees',
    bill.month.reports >= 1 && Math.abs(bill.month.spent_inr - bill.month.spent_usd * px.ai_inr_per_usd) < 0.01
    && bill.month.budget_usd === Number(await one(`select num from public.game_params where key = 'consultant_budget_usd_month'`)), JSON.stringify(bill.month));
  ok('only game admins read the bill, and it writes nothing (it ran in a read-only transaction)', /Admins only/.test(no), no);
}
