// Each firm's knowledge bank (migration 0081, spec 25.9; consultant firms, step 4 of 5): a finished report under a hire
// leaves a case card for each action it advised and a market note for each city pair its client flies; a case is taken
// when the airline runs the action within 28 days, and judged against the world's middle airline after 4 and 13 weeks;
// the casebook shows a firm's judged cases (never another client's name or revenue) and market notes from other worlds
// only; it is offered only when there is something in it and never through the door; the scorecard is public.
export async function checks64(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('Each firm\'s knowledge bank (0081)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const CR = 10_000_000, R = 10 * CR;   // ₹10 crore of tickets a day
  const budgetOn = (await q(`select id from public.ai_models where band = 'budget' and active`)).map((r) => r.id);
  await q(`update public.ai_models set active = false where band = 'budget'`);

  const who = (await q(`select has_function_privilege('authenticated', 'game.firm_learn(uuid)', 'execute') learn,
      has_function_privilege('authenticated', 'game.firm_casebook(text, uuid, text)', 'execute') book,
      (select inside_only from public.consultant_lookups where name = 'casebook') inside,
      (select count(*) from game.lookup_gaps())::int gaps`))[0];
  const outside = (await one(`select public.lookup_list(true)`)).map((l) => l.name);
  const inside = (await one(`select public.lookup_list(false)`)).map((l) => l.name);
  ok('the casebook is a look-up for the game\'s own consultant only: listed inside, never at the door; no player may run the knowledge bank\'s functions',
    who.inside && !who.learn && !who.book && who.gaps === 0 && inside.includes('casebook') && !outside.includes('casebook'), JSON.stringify(who));

  // ---------- two worlds in India, 5 places each ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await setp({ sale_weeks: 52, consultant_open: 1, consultant_per_day: 50, consultant_per_quarter: 50, consultant_needs_hire: 1 });
  const PX = '00000000-0000-0000-0000-0000000064a1', PY = '00000000-0000-0000-0000-0000000064a2', PZ = '00000000-0000-0000-0000-0000000064a3';
  const PV = '00000000-0000-0000-0000-0000000064b1';
  const W1 = '00000000-0000-0000-0000-0000000064f1', W2 = '00000000-0000-0000-0000-0000000064f2';
  await q(`insert into auth.users (id) values ($1), ($2), ($3), ($4) on conflict do nothing`, [PX, PY, PZ, PV]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Case X', false), ($2, 'Case Y', false), ($3, 'Case Z', false), ($4, 'Case V', false)
           on conflict (user_id) do update set is_admin = false`, [PX, PY, PZ, PV]);
  for (const [w, n, code] of [[W1, 'Test 64a', 'test6481'], [W2, 'Test 64b', 'test6482']]) {
    await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
      values ($1, $2, 0.1, 5, false, 0, true, 'v2', 0)`, [w, n]);
    await q(`insert into public.world_secrets (world_id, invite_code) values ($1, $2)`, [w, code]);
  }
  await as(PX); const X = await one(`select public.found_airline('test6481', 'Case Air', 'KX', 'DEL')`);
  await as(PY); const Y = await one(`select public.found_airline('test6481', 'Middle Air', 'KY', 'BOM')`);
  await as(PZ); const Z = await one(`select public.found_airline('test6481', 'Third Air', 'KZ', 'BLR')`);
  await as(PV); const V = await one(`select public.found_airline('test6482', 'Far Air', 'KV', 'DEL')`);
  await as(null);
  for (const w of [W1, W2]) { await q(`select public.admin_start_world($1)`, [w]); await q(`select game.run_day($1)`, [w]); }
  const setDay = async (w, d) => q(`update public.worlds set game_day = $2 where id = $1`, [w, d]);
  await setDay(W1, 100); await setDay(W2, 100);

  // the books: ₹10 crore a day each; operating margin 10% for all up to day 103; days 104 to 131 X 20%, Y 12%, Z 8%;
  // days 167 to 194 X 5%, Y and Z 10%
  const margin = (al, d) => d <= 103 ? 0.10 : d <= 131 ? { [X]: 0.20, [Y]: 0.12, [Z]: 0.08 }[al] : d <= 166 ? 0.10 : { [X]: 0.05, [Y]: 0.10, [Z]: 0.10 }[al];
  const books = async (from, to) => { for (const al of [X, Y, Z, V]) {   // written as the days pass: the last 28 days count up to today
    const rows = [];
    for (let d = from; d <= to; d++) rows.push(`('${al}', ${d}, ${R}, 0, ${Math.round(R * (1 - (al === V ? 0.1 : margin(al, d))))})`);
    await q(`insert into public.airline_daily (airline_id, game_day, rev_ticket, rev_anc, c_other) values ${rows.join(',')}`);
  } };
  await q(`delete from public.airline_daily where airline_id = any ($1)`, [[X, Y, Z, V]]);
  await books(60, 100);
  // a route each on DEL-BOM, flown weeks 10 to 14: X fills 60% of its seats in world 1, V 80% in world 2
  const route = async (al, w, load, fare) => {
    const id = await one(`insert into public.routes (world_id, airline_id, origin, dest, fare_econ, opened_day) values ($1, $2, 'DEL', 'BOM', 6000, 1) returning id`, [w, al]);
    for (let wk = 10; wk <= 14; wk++)
      await q(`insert into public.route_weeks (route_id, week, world_id, airline_id, seats_e, flown_e, flown_b, rev_flown_e, rev_flown_b, bk_l, bk_cx)
               values ($1, $2, $3, $4, 1000, $5, 0, $6, 0, $5, $7)`, [id, wk, w, al, 1000 * load, 1000 * load * fare, 100 * load]);
    return id;
  };
  const RX = await route(X, W1, 0.6, 5000), RV = await route(V, W2, 0.8, 7000);
  await q(`update public.worlds set fare_index = 1 where id in ($1, $2)`, [W1, W2]);
  const ref = Number(await one(`select ref_fare from public.markets where a = 'BOM' and b = 'DEL'`));

  const base = await one(`select game.firm_score('banyan')`);
  // ---------- V's report in world 2: nothing in the casebook yet ----------
  await as(PV);
  await q(`select public.hire_firm($1, 'banyan', 'commercial', 3)`, [V]);
  const sv = await one(`select public.consultant_start($1)`, [V]);
  await as(null);
  ok('a firm with nothing in its casebook neither offers it nor reads it first',
    !sv.lookups.some((l) => l.name === 'casebook') && !sv.opening.read_first.includes('casebook'), JSON.stringify(sv.opening));
  const repV = { summary: 'ok', problems: [{ title: 'p', evidence: 'e', tag: 'Likely' }],
    actions: [{ title: 'Sell the network the balanced way', fn: 'set_rm_network', args: { strategy: 'balanced', overbook: 'normal' } }] };
  await q(`select public.consultant_finish($1, true, $2, 100, 0, 10, 0.001, null, 'anthropic:claude-sonnet-5-5')`, [sv.report_id, JSON.stringify(repV)]);
  const noteV = (await q(`select a, b, weeks, round(load, 3)::float load, round(fare_ratio, 3)::float fr, round(cx_share, 3)::float cx from public.firm_notes where airline_id = $1`, [V]))[0];
  ok('a finished report leaves the firm a market note on each city pair its client flies, from its flown weeks: seats filled, fare paid against the reference fare, the share connecting',
    noteV && noteV.a === 'BOM' && noteV.b === 'DEL' && noteV.weeks === 5 && noteV.load === 0.8 && Math.abs(noteV.fr - Math.round(7000 / ref * 1000) / 1000) < 0.002 && noteV.cx === 0.1,
    JSON.stringify({ noteV, ref }));

  // ---------- X's report in world 1 ----------
  await as(PX);
  const h = await one(`select public.hire_firm($1, 'banyan', 'commercial', 6)`, [X]);
  const sx = await one(`select public.consultant_start($1)`, [X]);
  await as(null);
  ok('once the firm has a note on a city pair this airline flies, from another world, the casebook is offered and read first',
    sx.lookups.some((l) => l.name === 'casebook') && sx.opening.read_first.at(-1) === 'casebook', JSON.stringify(sx.opening));
  const repX = { summary: 'ok', problems: [{ title: 'p', evidence: 'e', tag: 'Likely' }],
    actions: [{ title: 'Let autopilot move fares', fn: 'set_pricing', args: { pricing: 'autopilot' } },
              { title: 'Feed the network on Delhi to Mumbai', fn: 'set_network', args: { route_id: RX, network: 'feed' } }] };
  await q(`select public.consultant_finish($1, true, $2, 100, 0, 10, 0.001, null, 'anthropic:claude-sonnet-5-5')`, [sx.report_id, JSON.stringify(repX)]);
  const cases = await q(`select fn, did, area, route_kind, made_day, revenue_28d::float rev, season, region from public.firm_cases where airline_id = $1 order by fn`, [X]);
  ok('each action the report advised becomes a case card: its area, what it did without any id, domestic or international, the quarter of the year',
    cases.length === 2 && cases[0].fn === 'set_network' && cases[0].did === 'set_network: network feed' && cases[0].route_kind === 'domestic'
    && cases[1].did === 'set_pricing: pricing autopilot' && cases[1].route_kind === null && cases.every((c) => c.area === 'commercial' && c.made_day === 101
    && c.season === 2 && c.region === 'india' && c.rev === 280 * CR), JSON.stringify(cases));
  const failed = await one(`select count(*)::int from public.firm_cases where report_id in (select id from public.consultant_reports where firm is null)`);
  ok('a report without a firm teaches nothing', failed === 0);

  await books(101, 194);
  // X ran set_pricing on day 103; set_network never
  await q(`insert into public.activity_log (world_id, game_day, airline_id, action, tbl, op) values ($1, 103, $2, 'public.set_pricing', 'airline_rm', 'update')`, [W1, X]);
  const view = async () => Object.fromEntries((await q(`select fn, game.case_view(c) v from public.firm_cases c where airline_id = $1`, [X])).map((r) => [r.fn, r.v]));
  await setDay(W1, 110);
  const v110 = await view();
  await setDay(W1, 131);
  const v131 = await view();
  await setDay(W1, 194);
  const v194 = await view();
  const r4 = Math.round(0.10 * 28 * R), r13 = Math.round(-0.05 * 28 * R);   // X's change against the middle of Y's and Z's (0 then 0)
  ok('a case is taken when the airline runs the action within 28 days of the report; its result is its operating margin\'s change against the world\'s middle airline, in rupees at its revenue after',
    v110.set_pricing.taken_day === 103 && v110.set_pricing.verdict === 'taken, too soon to tell'
    && v131.set_pricing.after_4_weeks_inr === r4 && v131.set_pricing.verdict === 'ahead after 4 weeks'
    && v194.set_pricing.after_13_weeks_inr === r13 && v194.set_pricing.verdict === 'failed'
    && v110.set_network.verdict === 'waiting to be taken' && v131.set_network.verdict === 'not taken', JSON.stringify({ v110, v131, v194 }));

  await q(`select game.firm_review('banyan')`);
  await q(`delete from public.activity_log where airline_id = $1`, [X]);
  const kept = await q(`select fn, taken_day, result_4w::float r4, result_13w::float r13, done from public.firm_cases where airline_id = $1 order by fn`, [X]);
  ok('the firm keeps what it learnt once known, so a case outlives the activity log (pruned after 90 days)',
    kept[1].taken_day === 103 && kept[1].r4 === r4 && kept[1].r13 === r13 && kept[1].done && kept[0].taken_day === null && kept[0].done,
    JSON.stringify(kept));

  // ---------- the casebook ----------
  const book = await one(`select public.consultant_data($1, 'casebook', '{}')`, [sx.report_id]);
  ok('the casebook shows the firm\'s judged cases with their result and verdict, the airline\'s own marked as its own, never another client\'s revenue',
    book.cases.length === 1 && book.cases[0].yours === true && book.cases[0].verdict === 'failed' && book.cases[0].after_13_weeks_inr === r13
    && /about this airline's size/.test(book.cases[0].where) && !/crore/.test(JSON.stringify(book.cases)) && /middle airline/.test(book.how_judged),
    JSON.stringify(book.cases));
  ok('what usually works counts judged cases by action: how many, how many worked, their average',
    book.what_usually_works.length === 1 && book.what_usually_works[0].action === 'set_pricing' && book.what_usually_works[0].judged === 1
    && book.what_usually_works[0].worked === 0 && Number(book.what_usually_works[0].average_inr) === r13, JSON.stringify(book.what_usually_works));
  const notes = book.market_notes;
  ok('market notes come from other worlds only: Delhi to Mumbai as the firm saw it in world 2 (80% of seats filled), never this world\'s own (60%)',
    notes.length === 1 && notes[0].pair === 'BOM-DEL' && notes[0].worlds === 1 && notes[0].seats_filled_pct === 80 && notes[0].connecting_pct === 10,
    JSON.stringify(notes));
  const bookV = await one(`select public.consultant_data($1, 'casebook', '{}')`, [sv.report_id]);
  ok('a client in another world reads the firm\'s cases without a name or a figure that would point to their airline; its notes come from world 1',
    bookV.cases.length === 1 && bookV.cases[0].yours === false && bookV.market_notes[0].seats_filled_pct === 60, JSON.stringify(bookV));
  const noFirm = (await q(`select id from public.consultant_reports where firm is null and status = 'done' limit 1`))[0]?.id;
  const nb = noFirm ? await one(`select public.consultant_data($1, 'casebook', '{}')`, [noFirm]) : { none: 'x' };
  ok('a report with no firm has no casebook', typeof nb.none === 'string', JSON.stringify(nb));

  // ---------- never through the door ----------
  await as(PX);
  const ind = await one(`select public.hire_firm($1, 'independent', null, 1)`, [X]);
  await as(null);
  const door = await one(`select public.door_call($1, 'casebook', '{}')`, [ind.door.key]);
  const doorList = (await one(`select public.door_open($1)`, [ind.door.key])).lookups.map((l) => l.name);
  ok('the door neither lists the casebook nor answers it (the player\'s own AI keeps its own notes)',
    /Unknown look-up/.test(door.error ?? '') && !doorList.includes('casebook') && doorList.includes('brief'), JSON.stringify(door));

  // ---------- the scorecard ----------
  await as(PX);
  const card = await one(`select public.firm_offer($1)`, [X]);
  await as(null);
  const sc = card.firms.find((f) => f.key === 'banyan').score;
  ok('the hire card shows each firm\'s record across every world: reports written, cases judged, how many worked, their average result; Independent has none',
    sc.reports === base.reports + 2 && sc.cases === base.cases + 3 && sc.judged === base.judged + 1 && sc.worked === base.worked
    && card.firms.find((f) => f.key === 'independent').score === null, JSON.stringify({ base, sc }));
  const pol = await q(`select c.relname t, c.relrowsecurity rls, string_agg(p.polname, ',' order by p.polname) pols
      from pg_class c left join pg_policy p on p.polrelid = c.oid where c.relname in ('firm_cases', 'firm_notes') group by 1, 2 order by 1`);
  ok('only game admins may read the case cards and notes (each carries a private airline): row-level security with the admins\' policy alone',
    pol.length === 2 && pol.every((r) => r.rls && r.pols === 'read_admin')
    && (await one(`select bool_and(not has_table_privilege('authenticated', t, 'insert') and not has_table_privilege('authenticated', t, 'update')
         and not has_table_privilege('anon', t, 'select')) from unnest(array['public.firm_cases', 'public.firm_notes']) t`)), JSON.stringify(pol));

  await q(`update public.consultant_hires set ended_day = 100 where id = $1`, [h.id]);
  await q(`update public.ai_models set active = true where id = any ($1)`, [budgetOn]);
}
