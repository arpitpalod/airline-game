// Consultant firms and hiring (migration 0080, spec 25.8; consultant firms, step 3 of 5): the rate card, who may hire,
// seats per place, the price that moves at quarter ends, a report under a hire (its firm's models, its area, no fee, its
// allowance), Independent's door for the hire's term, the world's rule, the budget, and the admin's view.
export async function checks63(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('Consultant firms and hiring (0080)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const err = async (sql, args) => { try { await q(sql, args); return ''; } catch (e) { return String(e.message); } };
  const CR = 10_000_000;
  // Kite's band as shipped: empty (checks_62 builds one; it is set aside here and put back at the end)
  const budgetOn = (await q(`select id from public.ai_models where band = 'budget' and active`)).map((r) => r.id);
  await q(`update public.ai_models set active = false where band = 'budget'`);

  // ---------- as shipped ----------
  const firms = await q(`select key, band, price_pct::float as pct, reports_month, seats_per_10::float as s10 from public.consultant_firms order by sort`);
  ok('four firms ship: Sterling on the top band at 3%, Banyan on mid at 2%, Kite on budget at 1%, Independent (the player\'s own AI) at 3%',
    firms.map((f) => `${f.key}:${f.band ?? ''}:${f.pct}:${f.reports_month}`).join() === 'sterling:top:0.03:4,banyan:mid:0.02:2,kite:budget:0.01:1,independent::0.03:0',
    JSON.stringify(firms));
  const areas = await q(`select key, fns from public.consultant_areas order by sort`);
  const fns = new Set((await q(`select fn from public.player_actions where consultant`)).map((r) => r.fn));
  ok('four areas ship, and every action an area offers is one the register lets the consultant recommend',
    areas.map((a) => a.key).join() === 'commercial,operations,finance,customer' && areas.every((a) => a.fns.length > 0 && a.fns.every((f) => fns.has(f))),
    JSON.stringify(areas.map((a) => [a.key, a.fns.filter((f) => !fns.has(f))])));
  const reg = await q(`select fn, consultant from public.player_actions where fn in ('hire_firm', 'end_hire', 'hire_new_key') order by sort`);
  const all = await one(`select public.action_list(false)`);
  ok('hiring is in the register (the consultant never recommends it) and the app\'s list of actions still reads',
    reg.length === 3 && reg.every((r) => !r.consultant) && (await q(`select * from game.register_gaps()`)).length === 0
    && all.find((a) => a.fn === 'hire_firm')?.fields?.[0]?.values?.length === 4, JSON.stringify(reg));
  const who = (await q(`select has_function_privilege('authenticated', 'public.hire_firm(uuid, text, text, int)', 'execute') hire,
      has_function_privilege('authenticated', 'public.firm_offer(uuid)', 'execute') offer,
      has_function_privilege('anon', 'public.hire_firm(uuid, text, text, int)', 'execute') hire_anon,
      has_function_privilege('authenticated', 'game.hire_pass(public.consultant_hires)', 'execute') pass_player`))[0];
  ok('players may hire and read the card; nobody signed out may hire; only the database makes a door\'s key',
    who.hire && who.offer && !who.hire_anon && !who.pass_player, JSON.stringify(who));

  // ---------- a small world: 5 places ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await setp({ sale_weeks: 52, consultant_open: 1, consultant_per_day: 50, consultant_per_quarter: 50, consultant_needs_hire: 1 });
  const P = '00000000-0000-0000-0000-0000000063a1', P2 = '00000000-0000-0000-0000-0000000063b1', P3 = '00000000-0000-0000-0000-0000000063c1';
  const W = '00000000-0000-0000-0000-0000000063f0';
  await q(`insert into auth.users (id) values ($1), ($2), ($3) on conflict do nothing`, [P, P2, P3]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Firm admin', true), ($2, 'Firm player', false), ($3, 'Firm player 2', false)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [P, P2, P3]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 63', 0.1, 5, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6380')`, [W]);
  await as(P);  const A = await one(`select public.found_airline('test6380', 'Admin Air', 'QA', 'DEL')`);
  await as(P2); const B = await one(`select public.found_airline('test6380', 'Big Air', 'QB', 'BOM')`);
  await as(P3); const C = await one(`select public.found_airline('test6380', 'Other Air', 'QC', 'BLR')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  for (let i = 0; i < 2; i++) await q(`select game.run_day($1)`, [W]);
  const day = Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const seats = await one(`select jsonb_object_agg(key, game.firm_seats($1, key)) from public.consultant_firms`, [W]);
  ok('seats scale with places: a 5-place world holds 1 Sterling client, 2 Banyan, 3 Kite; Independent has no limit',
    seats.sterling === 1 && seats.banyan === 2 && seats.kite === 3 && seats.independent === null, JSON.stringify(seats));

  // revenue over the last 28 days: B and C ₹300 crore, A nothing
  const revenue = async (al, crore) => {
    await q(`delete from public.airline_daily where airline_id = $1`, [al]);
    for (let k = 0; k < 10; k++) await q(`insert into public.airline_daily (airline_id, game_day, rev_ticket, rev_anc) values ($1, $2, $3, 0)`, [al, day - k, crore * CR / 10]);
  };
  await revenue(B, 300); await revenue(C, 300);
  await q(`insert into public.airline_daily (airline_id, game_day, rev_ticket, rev_anc) values ($1, $2, $3, 0)`, [B, day - 40, 999 * CR]);   // older than 28 days: not counted

  // ---------- who may hire ----------
  await q(`delete from public.airline_daily where airline_id = $1`, [C]);
  await as(P3);
  const small = await one(`select public.firm_offer($1)`, [C]);
  const no = await err(`select public.hire_firm($1, 'banyan', 'commercial', 1)`, [C]);
  await as(null);
  ok('an airline under ₹250 crore of revenue over 28 days cannot hire, and the card says so',
    small.big_enough === false && /at least ₹250/.test(no), `${no} · ${small.revenue_28d}`);
  await revenue(C, 300);

  await as(P2);
  const card = await one(`select public.firm_offer($1)`, [B]);
  await as(null);
  const f = (k) => card.firms.find((x) => x.key === k);
  ok('the card prices each firm from the last 28 days only: Banyan ₹6 crore a month for one area, ₹12 crore for the whole airline; Sterling ₹9 and ₹18; Kite not taking clients until its band is built',
    card.big_enough === true && Number(card.revenue_28d) === 300 * CR && Number(f('banyan').month_area_inr) === 6 * CR && Number(f('banyan').month_whole_inr) === 12 * CR
    && Number(f('sterling').month_area_inr) === 9 * CR && Number(f('sterling').month_whole_inr) === 18 * CR && /Not taking clients/.test(f('kite').why_not ?? '')
    && card.areas.length === 4, JSON.stringify(card.firms.map((x) => [x.key, x.month_area_inr, x.month_whole_inr, x.why_not])));

  const cash0 = Number(await one(`select cash_inr from public.airline_finance where airline_id = $1`, [B]));
  await as(P2);
  const h = await one(`select public.hire_firm($1, 'banyan', 'commercial', 3)`, [B]);
  const again = await err(`select public.hire_firm($1, 'sterling', null, 1)`, [B]);
  await as(null);
  const cash1 = Number(await one(`select cash_inr from public.airline_finance where airline_id = $1`, [B]));
  ok('hiring Banyan for Commercial for 3 months is paid in full at once (₹18 crore) and gives 6 reports over 12 game weeks; a second firm is refused while it runs',
    Number(h.price_inr) === 18 * CR && Math.round(cash0 - cash1) === 18 * CR && h.reports === 6 && h.left === 6 && h.area === 'commercial'
    && /already has a firm/.test(again), `${JSON.stringify(h)} · ${again}`);
  const row = (await q(`select end_day - start_day as days, mult::float from public.consultant_hires where id = $1`, [h.id]))[0];
  ok('a month is 4 game weeks', row.days === 84 && row.mult === 1, JSON.stringify(row));

  await as(P3);
  const cs = await one(`select public.hire_firm($1, 'sterling', null, 1)`, [C]);
  await as(P);
  const full = await err(`select public.hire_firm($1, 'sterling', 'finance', 1)`, [A]);
  const kite = await err(`select public.hire_firm($1, 'kite', 'operations', 1)`, [A]);
  await as(null);
  ok('Sterling\'s only seat goes to the first airline; the next is told it is full, admin or not; Kite takes no client before its band exists',
    cs.firm === 'sterling' && cs.area_name === 'Whole airline' && Number(cs.price_inr) === 18 * CR && /full/.test(full) && /not taking clients/.test(kite),
    `${full} · ${kite}`);

  // ---------- a report under the hire ----------
  await as(P2);
  const st = await one(`select public.consultant_status($1)`, [B]);
  const sr = await one(`select public.consultant_start($1)`, [B]);
  await as(null);
  const areaFns = areas.find((a) => a.key === 'commercial').fns;
  ok('under a hire the report costs nothing more, is written by the firm\'s band and counts against the hire',
    st.can_ask === true && Number(st.fee_inr) === 0 && st.hire?.firm === 'banyan' && sr.band === 'mid' && sr.firm === 'banyan' && sr.area === 'commercial'
    && Number(sr.fee_inr) === 0 && Number(await one(`select used from public.consultant_hires where id = $1`, [h.id])) === 1
    && (await one(`select firm || ' ' || hire_id from public.consultant_reports where id = $1`, [sr.report_id])) === `banyan ${h.id}`,
    JSON.stringify({ st, sr: { band: sr.band, firm: sr.firm, area: sr.area, fee: sr.fee_inr } }));
  ok('it covers its area only: the area\'s brief is added to the playbook, only its actions are offered, its look-ups are read first',
    sr.playbook.includes('## The area you were hired for') && sr.playbook.includes('You were hired for Commercial')
    && sr.actions.length > 0 && sr.actions.every((a) => areaFns.includes(a.fn)) && !sr.actions.some((a) => a.fn === 'set_hedge')
    && sr.opening.read_first.join() === 'brief,actions,selling' && /covers Commercial only/.test(sr.opening.ask),
    JSON.stringify({ fns: sr.actions.map((a) => a.fn), opening: sr.opening }));
  await q(`select public.consultant_finish($1, true, '{"summary": "ok"}', 100, 0, 10, 0.001, null, 'anthropic:claude-sonnet-5-5')`, [sr.report_id]);
  await as(P2);
  const sr2 = await one(`select public.consultant_start($1)`, [B]);
  await as(null);
  await q(`select public.consultant_finish($1, false, null, 0, 0, 0, 0, 'test', null)`, [sr2.report_id]);
  ok('a report under a hire that could not be written goes back to the hire', Number(await one(`select used from public.consultant_hires where id = $1`, [h.id])) === 1);
  await q(`update public.consultant_hires set used = reports where id = $1`, [h.id]);
  await as(P2);
  const used = await one(`select public.consultant_status($1)`, [B]);
  await as(null);
  ok('once its reports are used up the hire asks for no more', used.can_ask === false && /used up/.test(used.reason), used.reason);

  await as(P2);
  await q(`select public.end_hire($1, $2)`, [B, h.id]);
  const twice = await err(`select public.end_hire($1, $2)`, [B, h.id]);
  const none = await one(`select public.consultant_status($1)`, [B]);
  await as(null);
  await setp({ consultant_needs_hire: 0 });
  await as(P2);
  const oneOff = await one(`select public.consultant_status($1)`, [B]);
  await as(null);
  await setp({ consultant_needs_hire: 1 });
  ok('ending a hire early pays nothing back; without a hire a player cannot ask for a report (consultant_needs_hire 0 brings back the one-off report for a fee)',
    oneOff.can_ask === true && Number(oneOff.fee_inr) > 0 &&
    /No such hire/.test(twice) && Math.round(Number(await one(`select cash_inr from public.airline_finance where airline_id = $1`, [B])) - cash1) === 0
    && none.can_ask === false && /Hire a firm/.test(none.reason), `${twice} · ${none.reason}`);

  // ---------- Independent: the player's own AI through a door for the hire's term ----------
  await as(P2);
  const ind = await one(`select public.hire_firm($1, 'independent', 'finance', 1)`, [B]);
  const dup = await err(`select public.hire_firm($1, 'independent', null, 1)`, [B]);
  await as(null);
  const opened = await one(`select (public.door_open($1)) ->> 'airline_code'`, [ind.door.key]);
  ok('Independent is always the whole airline, so 6% a month (₹18 crore here), opens a door whose key is shown once, one door at a time',
    ind.firm === 'independent' && ind.area === null && Number(ind.price_inr) === 18 * CR && /^door_[0-9a-f]{64}$/.test(ind.door.key)
    && opened === 'QB' && ind.door_open === true && /already has a door/.test(dup), dup);
  await as(P2);
  const k2 = await one(`select public.hire_new_key($1)`, [B]);
  await as(null);
  const oldKey = await err(`select public.door_open($1)`, [ind.door.key]);
  ok('a new key stops the old one at once', /closed/.test(oldKey) && (await one(`select (public.door_open($1)) ->> 'airline_code'`, [k2.key])) === 'QB', oldKey);
  await q(`update public.worlds set game_day = game_day + 29 where id = $1`, [W]);
  const late = await err(`select public.door_open($1)`, [k2.key]);
  await q(`update public.worlds set game_day = game_day - 29 where id = $1`, [W]);
  ok('the door closes by itself when the hire\'s 4 game weeks are over', /closed/.test(late), late);

  // ---------- the price moves at quarter ends ----------
  // quarters count from firm_from_day; Sterling (1 seat) full at the first quarter's end, empty at the second
  await q(`delete from public.consultant_hires where world_id = $1 and firm = 'sterling'`, [W]);
  await q(`insert into public.world_params (world_id, key, num, public) values ($1, 'firm_from_day', 0, true)
           on conflict (world_id, key) do update set num = 0`, [W]);
  await q(`insert into public.consultant_hires (world_id, airline_id, firm, start_day, end_day, months, price_inr, revenue_28d, mult)
           values ($1, $2, 'sterling', 80, 100, 1, 0, 0, 1)`, [W, C]);
  const saved = Number(await one(`select game_day from public.worlds where id = $1`, [W]));
  const multAt = async (d) => { await q(`update public.worlds set game_day = $2 where id = $1`, [W, d]);
    return Number(await one(`select game.firm_mult($1, 'sterling')`, [W])); };
  const m1 = await multAt(100), m2 = await multAt(200), m9 = await multAt(91 * 12 + 5);
  await q(`update public.world_params set num = 182 where world_id = $1 and key = 'firm_from_day'`, [W]);
  const mFrom = await multAt(200);
  await q(`update public.worlds set game_day = $2 where id = $1`, [W, saved]);
  ok('a firm full at a quarter\'s end costs 10% more, one with a third of its seats or fewer taken 10% less, never under half its rate card; quarters before firms opened do not count',
    Math.abs(m1 - 1.1) < 1e-9 && Math.abs(m2 - 0.99) < 1e-9 && Math.abs(m9 - 0.5) < 1e-9 && mFrom === 1, JSON.stringify({ m1, m2, m9, mFrom }));
  await q(`delete from public.consultant_hires where world_id = $1 and firm = 'sterling' and start_day = 80`, [W]);
  await q(`update public.world_params set num = 1000000 where world_id = $1 and key = 'firm_from_day'`, [W]);

  // ---------- the month's AI budget and the world's rule ----------
  await q(`update public.consultant_reports set cost_usd = 13 where id = $1`, [sr.report_id]);   // 13 of 15 dollars: past 80%
  await as(P3);
  const booked = await err(`select public.hire_firm($1, 'banyan', 'operations', 1)`, [C]);
  await as(P);
  const adm = await one(`select public.hire_firm($1, 'banyan', 'operations', 1)`, [A]);   // admins test even then, and without revenue
  await as(null);
  ok('past 80% of the month\'s AI budget the firms on the game\'s AI take no new client; an admin may still hire to test, and pays nothing on no revenue',
    /fully booked/.test(booked) && adm.firm === 'banyan' && Number(adm.price_inr) === 0, booked);
  await q(`update public.consultant_reports set cost_usd = 0.001 where id = $1`, [sr.report_id]);
  await q(`insert into public.world_params (world_id, key, num, public) values ($1, 'firm_price_mult', 0, true)
           on conflict (world_id, key) do update set num = 0`, [W]);
  await as(P3);
  const freeCard = await one(`select public.firm_offer($1)`, [C]);
  await as(null);
  ok('in a world founded Free the firms charge nothing', Number(freeCard.firms.find((x) => x.key === 'banyan').month_area_inr) === 0
    && (await one(`select vals ->> 'firm_price_mult' from public.world_options where setting = 'consultant' and option = 'premium'`)) === '1.5');

  // ---------- the admins' view ----------
  await as(P2);
  const notAdmin = await err(`select public.admin_firms($1)`, [W]);
  await as(P);
  const view = await one(`select public.admin_firms($1)`, [W]);
  await q(`select public.admin_set_firm('kite', '{"seats_per_10": 4, "price_pct": 0.015}')`);
  await as(null);
  const ban = view.firms.find((x) => x.key === 'banyan');
  ok('game admins see every firm\'s seats, clients, fees and AI cost, and may change a rate card',
    /Admins only/.test(notAdmin) && ban.hires === 2 && Number(ban.fees_inr) === 18 * CR && ban.reports === 1 && view.hires.length === 3
    && (await one(`select price_pct::float || ' ' || seats_per_10::float from public.consultant_firms where key = 'kite'`)) === '0.015 4',
    `${notAdmin} · ${JSON.stringify({ ban, hires: view.hires.length })}`);
  await q(`update public.consultant_firms set seats_per_10 = 5, price_pct = 0.01 where key = 'kite'`);
  await q(`update public.ai_models set active = true where id = any ($1)`, [budgetOn]);
}
