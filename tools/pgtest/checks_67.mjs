// Project memory, phase 2 (migration 0085, docs/PROJECT-MEMORY.md): drafts, approval, superseding, history, rights.
export async function checks67(t) {
  const { q, one, ok, as } = t;
  const fails = async (sql, p) => { try { await q(sql, p); return ''; } catch (e) { return e.message; } };
  await as(null);
  console.log('Project memory (0085)');
  const src = JSON.stringify([{ type: 'pr', reference: '127', quote: 'agreed' }]);
  const add = (title, body, sources = src, replaces = null) =>
    one(`select memory.propose('product decision', $1, $2, 'because', $3::jsonb, 'ai', $4)`, [title, body, sources, replaces]);
  const found = async (text, history = false) => (await q(`select title, status from memory.search($1, null, $2)`, [text, history])).map((r) => r.title);

  const bare = await add('No source yet', 'Profit leaves out extras.', '[]');
  ok('a draft is not searchable and cannot be approved without a source',
    (await found('profit')).length === 0 && /needs a source/.test(await fails(`select memory.approve($1)`, [bare])));
  const a = await add('Profit without extras', 'Route profit leaves out extras.');
  await q(`select memory.approve($1)`, [a]);
  const b = await add('Profit with extras', 'Route profit includes extras.', src, a);
  ok('an approved memory is found, and its replacement draft does not show yet', (await found('route profit')).join() === 'Profit without extras');
  await q(`select memory.approve($1)`, [b]);
  ok('superseding keeps both: search gives only the new one, history gives both',
    (await found('route profit')).join() === 'Profit with extras' && (await found('route profit', true)).length === 2);
  ok('approved memories are not edited, and history cannot be changed or deleted',
    /Only a draft/.test(await fails(`select memory.edit($1, 'product decision', 'xxx', 'yyy', '')`, [b]))
    && /never edited/.test(await fails(`update memory.versions set body = 'x y z'`))
    && /never edited/.test(await fails(`delete from memory.entries where id = $1`, [a])));
  ok('a key or an email is refused', /not saved/.test(await fails(`select memory.propose('known issue', 'Key', $1, '', '[]')`, ['password: abc123']))
    && /not saved/.test(await fails(`select memory.propose('known issue', 'Mail', 'write to a.b@example.com', '', '[]')`)));
  const g = (await q(`select has_table_privilege('studio_writer', 'memory.entries', 'select') t_read,
      has_table_privilege('studio_writer', 'memory.entries', 'insert') t_write,
      has_function_privilege('studio_writer', 'memory.approve(uuid)', 'execute') approve,
      has_schema_privilege('anon', 'memory', 'usage') anon, has_schema_privilege('authenticated', 'memory', 'usage') player,
      has_function_privilege('authenticated', 'memory.search(text,text,boolean)', 'execute') player_fn`))[0];
  ok('only the functions, only for studio_writer; players cannot reach memory',
    !g.t_read && !g.t_write && g.approve && !g.anon && !g.player && !g.player_fn, JSON.stringify(g));
  const r = (await q(`select has_function_privilege('studio_reader', 'memory.search(text,text,boolean)', 'execute') search,
      has_function_privilege('studio_reader', 'memory.approve(uuid)', 'execute') approve,
      has_function_privilege('studio_reader', 'memory.propose(text,text,text,text,jsonb,text,uuid)', 'execute') propose,
      pg_has_role('studio_reader', 'studio_writer', 'member') member`))[0];
  ok('the login the builder holds can search and nothing else', r.search && !r.approve && !r.propose && !r.member, JSON.stringify(r));
  const h = (await q(`select pg_has_role('studio_reader', 'studio_history_access', 'member') reader,
      pg_has_role('studio_writer', 'studio_history_access', 'member') writer`))[0];
  ok('saved chats: only the writer login can reach them, not the one the builder holds (0086)', h.writer && !h.reader, JSON.stringify(h));
  const all = await one(`select memory.export()`);
  ok('the export holds every entry with its versions and sources', all.length === 3 && all.every((e) => e.versions.length >= 1));
}
