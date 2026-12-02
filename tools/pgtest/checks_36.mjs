// The consultant's conversation with Claude, kept for admins (migration 0050, spec 14.25).
export async function checks36(t) {
  const { q, one, ok, as, fails } = t;
  await as(null);
  console.log('The consultant\'s trace, for admins (0050)');
  const ADMIN = '00000000-0000-0000-0000-0000000036a1', P = '00000000-0000-0000-0000-0000000036b1';
  for (const id of [ADMIN, P]) await q(`insert into auth.users (id) values ($1) on conflict do nothing`, [id]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Admin 36', true) on conflict (user_id) do update set is_admin = true`, [ADMIN]);
  const A = await one(`select al.id from public.airlines al join public.worlds w on w.id = al.world_id where w.name = 'Test 33' and not al.is_ai`);
  const W = await one(`select world_id from public.airlines where id = $1`, [A]);
  const owner0 = await one(`select user_id from public.airlines where id = $1`, [A]);
  await q(`update public.airlines set user_id = $1 where id = $2`, [P, A]);   // a player of its own, for the read checks
  const rep = await one(`insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr) values ($1, $2, $3, 1, 0) returning id`, [A, W, P]);

  const turn = (n) => ({ turn: n, content: [{ type: 'text', text: `turn ${n}` }], results: [{ name: 'overview', content: 'x'.repeat(50) }] });
  await q(`set role service_role`);
  await q(`select public.consultant_trace($1, $2)`, [rep, { fn_version: 3, turns: [turn(1)] }]);
  await q(`select public.consultant_trace($1, $2)`, [rep, { fn_version: 3, turns: [turn(1), turn(2)], end: { ok: true } }]);
  await q(`reset role`);
  const tr = await one(`select to_jsonb(x) from public.consultant_traces x where report_id = $1`, [rep]);
  ok('the edge function saves the trace after each turn; the latest replaces the one before', tr.trace.turns.length === 2 && tr.trace.end.ok === true
    && tr.chars > 100, `${tr.trace.turns.length} turns, ${tr.chars} characters`);

  await as(P);
  await q(`set role authenticated`);
  await fails('a player cannot write a trace', `select public.consultant_trace('${rep}', '{}')`, /permission denied/);
  const seenP = Number(await one(`select count(*) from public.consultant_traces where report_id = $1`, [rep]));
  const seenR = Number(await one(`select count(*) from public.consultant_reports where id = $1`, [rep]));
  await q(`reset role`);
  await as(ADMIN);
  await q(`set role authenticated`);
  const seenA = Number(await one(`select count(*) from public.consultant_traces where report_id = $1`, [rep]));
  await q(`reset role`);
  await as(null);
  ok('admins read the trace; the player reads the report but not its trace', seenA === 1 && seenP === 0 && seenR === 1, `admin ${seenA}, player ${seenP}, report ${seenR}`);

  await fails('a trace needs its report', `select public.consultant_trace('00000000-0000-0000-0000-000000000000', '{}')`, /No report with that id/);
  const big = { fn_version: 3, turns: [{ turn: 1, content: [], results: [{ name: 'routes', content: 'y'.repeat(8_100_000) }] }] };
  await q(`select public.consultant_trace($1, $2)`, [rep, big]);
  const cut = await one(`select jsonb_build_object('chars', chars, 'cut', trace->>'cut', 'results', trace->'turns'->0->'results', 'len', length(trace::text)) from public.consultant_traces where report_id = $1`, [rep]);
  ok('a runaway trace keeps its outline without the look-up results', /over 8 million/.test(cut.cut) && cut.results === null && cut.len < 1000 && cut.chars > 8e6,
    `${cut.chars} characters sent, ${cut.len} kept`);

  await q(`delete from public.consultant_reports where id = $1`, [rep]);
  await q(`update public.airlines set user_id = $1 where id = $2`, [owner0, A]);
  ok('the trace goes with its report', Number(await one(`select count(*) from public.consultant_traces where report_id = $1`, [rep])) === 0);
}
