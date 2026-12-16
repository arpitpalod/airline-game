// Reports with no clock and the consultant exam (migration 0083, spec 25.10). A report's conversation is handed from one
// run of the edge function to the next with a one-time key; a report is stalled only after its last sign of life; the
// exam has every firm write on the same airlines of a paused world, then runs each airline forward untouched and with
// each firm's advice, rolled back every time, from the same random seed.
export async function checks66(t) {
  const { q, one, ok, as } = t;
  const fails = async (sql, params) => { try { await q(sql, params); return null; } catch (e) { return e.message; } };
  await as(null);
  console.log('Reports with no clock and the consultant exam (0083)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const budgetOn = (await q(`select id from public.ai_models where band = 'budget' and active`)).map((r) => r.id);
  await q(`update public.ai_models set active = false where band = 'budget'`);

  // ---------- grants and the bands ----------
  const g = (await q(`select has_function_privilege('authenticated', 'public.consultant_hold(uuid, int, text, jsonb)', 'execute') hold,
      has_function_privilege('authenticated', 'public.consultant_resume(uuid, int, text)', 'execute') resume,
      has_function_privilege('authenticated', 'public.consultant_exam_open(uuid, text)', 'execute') open,
      has_function_privilege('authenticated', 'game.exam_score_step()', 'execute') score,
      has_function_privilege('authenticated', 'public.admin_exam_start(uuid)', 'execute') start,
      (select count(*) from public.ai_bands where wait_seconds is not null)::int waits,
      (select count(*) from game.register_gaps())::int reg, (select count(*) from game.lookup_gaps())::int look`))[0];
  ok('no band holds its models to 60 seconds any more; only the edge function may hand a report over or open an exam report; admins start an exam',
    g.waits === 0 && !g.hold && !g.resume && !g.open && !g.score && g.start && g.reg === 0 && g.look === 0, JSON.stringify(g));

  // ---------- a world: three airlines with tickets sold, X the biggest ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await setp({ sale_weeks: 52, consultant_open: 1, consultant_per_day: 50, consultant_per_quarter: 50, consultant_needs_hire: 0,
               exam_airlines: 2, exam_weeks: 2, consultant_stall_minutes: 10 });
  const PX = '00000000-0000-0000-0000-0000000066a1', PY = '00000000-0000-0000-0000-0000000066a2', PZ = '00000000-0000-0000-0000-0000000066a3';
  const AD = '00000000-0000-0000-0000-0000000066ad', W = '00000000-0000-0000-0000-0000000066f1';
  await q(`insert into auth.users (id) values ($1), ($2), ($3), ($4) on conflict do nothing`, [PX, PY, PZ, AD]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Exam X', false), ($2, 'Exam Y', false), ($3, 'Exam Z', false), ($4, 'Exam admin', true)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [PX, PY, PZ, AD]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
           values ($1, 'Test 66', 0.1, 5, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6683')`, [W]);
  await as(PX); const X = await one(`select public.found_airline('test6683', 'Exam Air', 'EX', 'DEL')`);
  await as(PY); const Y = await one(`select public.found_airline('test6683', 'Second Air', 'EY', 'BOM')`);
  await as(PZ); const Z = await one(`select public.found_airline('test6683', 'Third Air', 'EZ', 'BLR')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]); await q(`select game.run_day($1)`, [W]);
  await q(`update public.worlds set game_day = 100 where id = $1`, [W]);
  await q(`delete from public.airline_daily where airline_id = any ($1)`, [[X, Y, Z]]);
  for (const [al, rev] of [[X, 3e8], [Y, 2e8], [Z, 1e8]]) {
    const rows = []; for (let d = 73; d <= 100; d++) rows.push(`('${al}', ${d}, ${rev}, 0, ${rev * 0.9})`);
    await q(`insert into public.airline_daily (airline_id, game_day, rev_ticket, rev_anc, c_other) values ${rows.join(',')}`);
  }

  // ---------- the hand-over ----------
  await as(PZ);
  const sz = await one(`select public.consultant_start($1)`, [Z]);
  await as(null);
  const R = sz.report_id;
  ok('a report is handed the most minutes it may take, and starts with a sign of life',
    sz.max_minutes === 30 && sz.wait_seconds === null && (await one(`select alive_at is not null from public.consultant_reports where id = $1`, [R])), JSON.stringify({ m: sz.max_minutes, w: sz.wait_seconds }));
  const h1 = 'a'.repeat(64), h2 = 'b'.repeat(64);
  await q(`update public.consultant_reports set alive_at = now() - interval '1 hour' where id = $1`, [R]);
  await q(`select public.consultant_hold($1, 1, $2, '{"turn": 3}')`, [R, h1]);
  const alive = await one(`select alive_at > now() - interval '1 minute' from public.consultant_reports where id = $1`, [R]);
  const wrong = await one(`select public.consultant_resume($1, 1, $2)`, [R, h2]);
  const oldHop = await one(`select public.consultant_resume($1, 0, $2)`, [R, h1]);
  const got = await one(`select public.consultant_resume($1, 1, $2)`, [R, h1]);
  const again = await one(`select public.consultant_resume($1, 1, $2)`, [R, h1]);
  ok('a hand-over saves the report with its key and is a sign of life; the next run takes it once, with the right key and run number only',
    alive && wrong === null && oldHop === null && got?.turn === 3 && again === null, JSON.stringify({ wrong, oldHop, got, again }));
  // a report quiet for 11 minutes, started an hour ago: stalled; one started an hour ago but alive a minute ago: busy
  await q(`select public.consultant_hold($1, 2, $2, '{"turn": 4}')`, [R, h1]);
  await q(`update public.consultant_reports set created_at = now() - interval '1 hour', alive_at = now() - interval '1 minute' where id = $1`, [R]);
  await as(PZ);
  const busy = await one(`select (public.consultant_status($1) ->> 'busy')::boolean`, [Z]);
  const stillBusy = await fails(`select public.consultant_start($1)`, [Z]);
  await as(null);
  await q(`update public.consultant_reports set alive_at = now() - interval '11 minutes' where id = $1`, [R]);
  await as(PZ);
  const s2 = await one(`select public.consultant_start($1)`, [Z]);
  await as(null);
  const r1 = (await q(`select status, error from public.consultant_reports where id = $1`, [R]))[0];
  const st = await one(`select count(*)::int from game.consultant_states where report_id = $1`, [R]);
  ok('a report is stalled only after 10 minutes with no sign of life, not 10 minutes after it began; a stalled one fails and its state goes',
    busy === true && /already being written/.test(stillBusy ?? '') && r1.status === 'failed' && r1.error === 'Did not finish' && st === 0, JSON.stringify({ busy, stillBusy, r1, st }));
  await q(`select public.consultant_finish($1, false, null, 0, 0, 0, 0, 'test')`, [s2.report_id]);

  // ---------- the exam ----------
  await as(PX);
  const notAdmin = await fails(`select public.admin_exam_start($1)`, [W]);
  await as(AD);
  const running = await fails(`select public.admin_exam_start($1)`, [W]);
  await as(null);
  await q(`update public.worlds set status = 'paused', paused_at = now() where id = $1`, [W]);
  await as(AD);
  const ex = await one(`select public.admin_exam_start($1)`, [W]);
  const twice = await fails(`select public.admin_exam_start($1)`, [W]);
  await as(null);
  const E = ex.exam_id;
  const er = (await q(`select game_day, weeks, firms, airlines::text[] airlines, status from public.consultant_exams where id = $1`, [E]))[0];
  const runs0 = await q(`select firm, airline_id, rank, status from public.consultant_exam_runs where exam_id = $1 order by firm nulls first, rank`, [E]);
  const withModels = (await q(`select f.key from public.consultant_firms f where f.active and f.band is not null
      and exists (select 1 from public.ai_models m where m.band = f.band and m.active) order by f.sort`)).map((r) => r.key);
  ok('only a game admin may start an exam, only in a paused world and one at a time; it takes the airlines with the most revenue and every firm with models, strongest first',
    /admin/i.test(notAdmin ?? '') && /Pause the world/.test(running ?? '') && /already running/.test(twice ?? '')
    && er.game_day === 100 && er.weeks === 2 && er.firms.join() === withModels.join() && er.airlines.join() === [X, Y].join()
    && runs0.length === 1 + 2 * withModels.length && runs0[0].firm === null, JSON.stringify({ notAdmin, running, twice, er, n: runs0.length }));

  const [F1, F2] = withModels;
  const o1 = await one(`select public.consultant_exam_open($1, $2)`, [E, F1]);
  const rep1 = (await q(`select airline_id, fee_inr::float fee, firm, band, exam_id, hire_id, user_id from public.consultant_reports where id = $1`, [o1.report_id]))[0];
  const band1 = await one(`select band from public.consultant_firms where key = $1`, [F1]);
  ok('an exam report is opened by the server for any airline: the firm\'s own band, the whole airline, no fee, no hire, marked as the exam\'s',
    rep1.airline_id === X && rep1.fee === 0 && rep1.firm === F1 && rep1.band === band1 && rep1.exam_id === E && rep1.hire_id === null
    && /whole airline/.test(o1.playbook) && o1.exam?.firm === F1 && o1.actions.length > 5, JSON.stringify({ rep1, exam: o1.exam }));
  const o2 = await one(`select public.consultant_exam_open($1, $2)`, [E, F1]);
  const o3 = await one(`select public.consultant_exam_open($1, $2)`, [E, F1]);
  const o4 = await one(`select public.consultant_exam_open($1, $2)`, [E, F2]);
  const o5 = await one(`select public.consultant_exam_open($1, $2)`, [E, F2]);
  ok('each firm opens its reports one airline at a time, and none once it has written them all',
    o2.report_id && o3 === null && (await one(`select airline_id from public.consultant_reports where id = $1`, [o2.report_id])) === Y && o4 && o5, '');
  // F1 on X: an own hangar (a real cost, at once); F1 on Y: no report; F2 on X: an action the game refuses; F2 on Y: none
  const fin = (id, ok_, report) => q(`select public.consultant_finish($1, $2, $3, 100, 0, 10, 0.002, $4)`, [id, ok_, report && JSON.stringify(report), ok_ ? null : 'no answer']);
  await fin(o1.report_id, true, { summary: 'x', problems: [], actions: [{ title: 'Own hangar', fn: 'set_maint_plan', args: { plan: 'hangar' } }] });
  await fin(o2.report_id, false, null);
  await fin(o4.report_id, true, { summary: 'x', problems: [], actions: [{ title: 'Not a lever', fn: 'not_a_lever', args: {} }] });
  const writing = await one(`select status from public.consultant_exams where id = $1`, [E]);
  await fin(o5.report_id, true, { summary: 'x', problems: [], actions: [] });
  const scoring = await one(`select status from public.consultant_exams where id = $1`, [E]);
  const cases = await one(`select count(*)::int from public.firm_cases where report_id in ($1, $2, $3)`, [o1.report_id, o4.report_id, o5.report_id]);
  ok('the exam waits for every report, then turns to scoring; an exam report teaches its firm nothing',
    writing === 'writing' && scoring === 'scoring' && cases === 0, JSON.stringify({ writing, scoring, cases }));

  // ---------- the scoring, one run a call, every run rolled back ----------
  const before = (await q(`select (select max(game_day) from public.airline_daily where airline_id = $1) d, (select maint_plan from public.airline_ops where airline_id = $1) plan,
      (select cash_inr::float from public.airline_finance where airline_id = $1) cash`, [X]))[0];
  const steps = [];
  for (let i = 0; i < 8; i++) { const s = await one(`select game.exam_score_step()`); steps.push(s); if (s === 'done' || s === 'idle') break; }
  const after = (await q(`select (select max(game_day) from public.airline_daily where airline_id = $1) d, (select maint_plan from public.airline_ops where airline_id = $1) plan,
      (select cash_inr::float from public.airline_finance where airline_id = $1) cash, (select game_day from public.worlds where id = $2) as wday,
      (select status from public.worlds where id = $2) ws`, [X, W]))[0];
  ok('the scorer runs the untouched world first, then each written report, one a call, and leaves the world exactly as it was',
    steps[0] === 'untouched scored' && steps.at(-1) === 'done' && steps.length === 5 && after.d === 100 && after.wday === 100 && after.ws === 'paused'
    && after.plan === before.plan && after.cash === before.cash, JSON.stringify({ steps, before, after }));
  const runs = await q(`select firm, airline_id, status, applied, result, ms from public.consultant_exam_runs where exam_id = $1 order by firm nulls first, rank`, [E]);
  const base = runs[0].result;
  const run = (f, a) => runs.find((r) => r.firm === f && r.airline_id === a);
  const gx1 = run(F1, X).result[X].op - base[X].op, gx2 = run(F2, X).result[X].op - base[X].op, gy2 = run(F2, Y).result[Y].op - base[Y].op;
  ok('a run with the advice applied differs where the advice costs money; one where nothing changed matches the untouched run to the rupee (the same random seed)',
    run(F1, X).applied[0].refused === null && gx1 < 0 && /not an action/.test(run(F2, X).applied[0].refused) && gx2 === 0 && gy2 === 0
    && run(F1, Y).status === 'failed' && base[X].op !== 0, JSON.stringify({ gx1, gx2, gy2, applied: run(F2, X).applied }));
  const res = await one(`select result from public.consultant_exams where id = $1`, [E]);
  const f1 = res.firms.find((f) => f.firm === F1), f2 = res.firms.find((f) => f.firm === F2);
  ok('the verdict: each firm\'s average gain and spread over the airlines it was scored on, and the order of the firms against the luck between airlines',
    res.weeks === 2 && f1.scored === 1 && f1.average_inr === Math.round(gx1) && f2.scored === 2 && f2.average_inr === 0
    && f1.airlines.find((a) => a.status === 'failed') && res.order.length === 1 && res.verdict === 'not in the order of their models',
    JSON.stringify(res));

  // ---------- a world that moves before it is scored ----------
  await as(AD);
  const ex2 = await one(`select public.admin_exam_start($1)`, [W]);
  await as(null);
  for (const f of withModels) for (;;) { const o = await one(`select public.consultant_exam_open($1, $2)`, [ex2.exam_id, f]); if (!o) break; await fin(o.report_id, true, { summary: 'x', problems: [], actions: [] }); }
  await q(`update public.worlds set game_day = 101 where id = $1`, [W]);
  const moved = await one(`select game.exam_score_step()`);
  const m2 = (await q(`select status, note from public.consultant_exams where id = $1`, [ex2.exam_id]))[0];
  ok('an exam whose world moved on before it was scored fails, and says why',
    moved === 'failed' && m2.status === 'failed' && /resumed or moved on/.test(m2.note), JSON.stringify({ moved, m2 }));

  await q(`update public.worlds set game_day = 100, status = 'running', paused_at = null where id = $1`, [W]);
  await setp({ consultant_needs_hire: 0 });
  await q(`update public.ai_models set active = true where id = any ($1)`, [budgetOn]);
}
