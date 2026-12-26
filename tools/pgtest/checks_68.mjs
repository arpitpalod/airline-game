// The consultant is told, in plain words, which levers stay off its list (card #130, migration 0087).
export async function checks68(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('The consultant is told which levers stay off its list (0087)');

  const pb = await one(`select body from public.consultant_playbook where active order by version desc limit 1`);
  const section = (pb.match(/## 19\. Never recommend[\s\S]*$/) ?? [''])[0];
  const named = ['set_fares', 'start_price_test', 'set_pilot_policy', 'set_ready', 'set_turn_mode', 'create_world',
    'hire_firm', 'end_hire', 'hire_new_key', 'lever_quote', 'rm_preview', 'connection_quote'];
  const rows = await q(`select fn, consultant from public.player_actions where fn = any($1::text[])`, [named]);
  const offered = rows.filter((r) => r.consultant).map((r) => r.fn);

  ok('the playbook has one section 19 that says which levers the consultant never recommends',
    section.length > 0 && (section.match(/## 19\. /g) ?? []).length === 1 && /never recommend/i.test(section),
    section.slice(0, 120));
  ok('every named lever is in that section, and no price or cut quote is',
    named.every((fn) => section.includes(`${fn}`)) && !/price_quote|cut_quote/.test(section));
  ok('every named lever is a refused row of the register (none of them is offered to the consultant)',
    rows.length === named.length && offered.length === 0, JSON.stringify({ rows: rows.length, offered }));
  const n = (await q(`select count(*)::int as rows, count(*) filter (where consultant)::int as offered from public.player_actions`))[0];
  ok('the register still has 18 actions the consultant may recommend and 25 it may not (unchanged by 0087)',
    n.offered === 18 && n.rows - n.offered === 25, JSON.stringify(n));
}
