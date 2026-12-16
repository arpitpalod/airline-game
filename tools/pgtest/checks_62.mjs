// Bands of models for the consultant (migration 0079, spec 25.7; consultant firms, step 2 of 5): top (Claude Opus), mid
// (Claude Sonnet, as until now) and budget (five to seven open models of about the same strength through OpenRouter,
// built from OpenRouter's own lists). A report is written by its band's models in order, each a fallback for the one
// before; the band sets its turns and quotes; the AI bill prices each report at the model that wrote it.
export async function checks62(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('Bands of models for the consultant (0079)');
  const setp = async (o) => { for (const [k, v] of Object.entries(o)) await q(`update public.game_params set num = $1 where key = $2`, [v, k]); };
  const err = async (sql, args) => { try { await q(sql, args); return ''; } catch (e) { return String(e.message); } };

  // ---------- the bands as shipped ----------
  const bands = await q(`select b.key, b.max_turns, b.max_quotes, (select jsonb_agg(m.id order by m.rank) from public.ai_models m where m.band = b.key) as models
                           from public.ai_bands b order by b.sort`);
  const band = (k) => bands.find((b) => b.key === k);
  ok('three bands ship: top on Claude Opus, mid on Claude Sonnet with today\'s 8 turns and 2 quotes, budget empty until it is built',
    bands.map((b) => b.key).join() === 'top,mid,budget' && band('top').models?.join() === 'anthropic:claude-opus-5-5'
    && band('mid').models?.join() === 'anthropic:claude-sonnet-5-5' && band('mid').max_turns === 8 && band('mid').max_quotes === 2
    && band('budget').models === null && band('budget').max_quotes === 0, JSON.stringify(bands));
  const sonnet = await one(`select jsonb_build_object('in', usd_mtok_in, 'out', usd_mtok_out, 'cr', usd_mtok_cache_read, 'cw', usd_mtok_cache_write)
                              from public.ai_models where id = 'anthropic:claude-sonnet-5-5'`);
  const px = await one(`select jsonb_object_agg(key, num) from public.game_params where key like 'consultant_usd_mtok_%'`);
  ok('the mid band\'s prices are the ones the bill used until now', Number(sonnet.in) === px.consultant_usd_mtok_in && Number(sonnet.out) === px.consultant_usd_mtok_out
    && Number(sonnet.cr) === px.consultant_usd_mtok_cache_read && Number(sonnet.cw) === px.consultant_usd_mtok_cache_write
    && (await one(`select value from game.settings where key = 'consultant_band'`)) === 'mid', JSON.stringify(sonnet));
  const who = (await q(`select has_function_privilege('authenticated', 'public.ai_band_build(jsonb, jsonb, timestamptz)', 'execute') as build_player,
      has_function_privilege('service_role', 'public.ai_band_build(jsonb, jsonb, timestamptz)', 'execute') as build_server,
      has_function_privilege('authenticated', 'public.ai_model_seen(text, boolean, text)', 'execute') as seen_player,
      has_function_privilege('authenticated', 'public.consultant_finish(uuid, boolean, jsonb, int, int, int, numeric, text, text)', 'execute') as finish_player`))[0];
  ok('only the server builds a band, marks a model seen or finishes a report', !who.build_player && who.build_server && !who.seen_player && !who.finish_player, JSON.stringify(who));

  // ---------- building the budget band from OpenRouter's lists ----------
  // as GET /api/v1/models and GET /api/v1/benchmarks send them: prices per token as text, scores per model
  const mdl = (id, name, pin, pout, o = {}) => ({ id, name, pricing: { prompt: String(pin), completion: String(pout) }, context_length: o.ctx ?? 131072,
    supported_parameters: o.tools === false ? ['temperature'] : ['tools', 'tool_choice', 'temperature'] });
  const models = [
    mdl('acme/alpha-1:free', 'Acme: Alpha 1 (free)', 0, 0),
    mdl('acme/beta-2:free', 'Acme: Beta 2 (free)', 0, 0),
    mdl('acme/gamma-3:free', 'Acme: Gamma 3 (free)', 0, 0),
    mdl('acme/delta-4:free', 'Acme: Delta 4 (free)', 0, 0),          // matched by its display name only
    mdl('acme/eps-5:free', 'Acme: Eps-5 (free)', 0, 0),          // matched by its name, punctuation aside
    mdl('acme/noscore:free', 'Acme: No Score (free)', 0, 0),         // no benchmark: left out, counted
    mdl('acme/zeta-6:free', 'Acme: Zeta 6 (free)', 0, 0),
    mdl('acme/eta-7:free', 'Acme: Eta 7 (free)', 0, 0),
    mdl('cheap/flash-4', 'Cheap: Flash 4', 0.00000014, 0.00000028),
    mdl('dear/max-9', 'Dear: Max 9', 0.000005, 0.000015),             // over the price cap
    mdl('acme/notools:free', 'Acme: No Tools (free)', 0, 0, { tools: false }),
    mdl('acme/tiny:free', 'Acme: Tiny (free)', 0, 0, { ctx: 8192 }),   // too small a window
    mdl('openrouter/free', 'Free router', 0, 0),
    mdl('openrouter/auto', 'Auto router', -1, -1),
  ];
  // Artificial Analysis retired its agentic and coding indexes: OpenRouter sends them as null; the band is built on intelligence_index
  const bm = (slug, name, sc) => ({ source: 'artificial-analysis', model_permaslug: slug, display_name: name, agentic_index: null, coding_index: null, intelligence_index: sc });
  const bench = [bm('acme/alpha-1', 'Alpha 1', 40), bm('acme/beta-2-20260101', 'Beta 2', 38), bm('acme/gamma-3', 'Gamma 3', 37),
    bm('someone/delta', 'Delta 4', 36), bm('other/eps', 'Eps 5', 35), bm('acme/zeta-6', 'Zeta 6', 20), bm('acme/eta-7', 'Eta 7', 15),
    bm('cheap/flash-4', 'Flash 4', 39), bm('dear/max-9', 'Max 9', 55), bm('acme/notools', 'No Tools', 41), bm('acme/tiny', 'Tiny', 42)];
  const built = await one(`select public.ai_band_build($1, $2, '2026-12-15T00:00:00Z')`, [JSON.stringify(models), JSON.stringify(bench)]);
  const bud = await q(`select model, rank, free, usd_mtok_in::float as pin, score::float as sc, score_of from public.ai_models where band = 'budget' order by rank`);
  // by score: 40 Alpha, 39 Flash (paid), 38 Beta, 37 Gamma, 36 Delta, 35 Eps, 20 Zeta, 15 Eta; the window of five from 40 to 36
  // has the best lowest score within 8 points, holds four free and one paid; free first by score, the paid one last
  ok('the budget band is the closest five to seven by intelligence score within 8 points, at least two free and one paid; free ones first by score, the paid one last',
    built.built === true && built.candidates === 8 && built.no_score === 1 && bud.map((m) => m.model).join() === 'acme/alpha-1:free,acme/beta-2:free,acme/gamma-3:free,acme/delta-4:free,cheap/flash-4'
    && bud.map((m) => m.rank).join() === '1,2,3,4,5' && bud.every((m) => m.score_of === 'intelligence_index') && bud.filter((m) => m.free).length === 4 && Math.abs(bud[4].pin - 0.14) < 1e-9,
    JSON.stringify({ built, bud }));
  ok('a model without tools, with a small window, over the price cap, or one of OpenRouter\'s own routers is never a candidate',
    !bud.some((m) => /notools|tiny|dear|openrouter/.test(m.model)) && /5 models, intelligence index 36\.0 to 40\.0/.test(await one(`select built_note from public.ai_bands where key = 'budget'`)),
    await one(`select built_note from public.ai_bands where key = 'budget'`));
  // no paid model among the candidates: nothing changes
  const free = models.filter((m) => !/cheap|dear/.test(m.id));
  const nob = await one(`select public.ai_band_build($1, $2)`, [JSON.stringify(free), JSON.stringify(bench)]);
  ok('when no group of models meets the rule the band stays as it was and the reason is given',
    nob.built === false && /one paid/.test(nob.why) && /1 more have no score/.test(nob.why) && Number(await one(`select count(*) from public.ai_models where band = 'budget'`)) === 5, JSON.stringify(nob));
  // a model answering, a model failing
  await q(`select public.ai_model_seen('openrouter:acme/alpha-1:free', false, 'HTTP 429: rate limited')`);
  await q(`select public.ai_model_seen('openrouter:acme/beta-2:free', true)`);
  const seen = await q(`select model, fails, last_fail, last_ok_at is not null as ok from public.ai_models where band = 'budget' and rank <= 2 order by rank`);
  ok('each call marks its model answered or failed, with the reason', seen[0].fails === 1 && /429/.test(seen[0].last_fail) && !seen[0].ok && seen[1].ok && seen[1].fails === 0, JSON.stringify(seen));

  // ---------- a report on a band ----------
  for (const r of t.w11Params) await q(`update public.game_params set num = $1 where key = $2`, [r.num, r.key]);
  await setp({ sale_weeks: 52, consultant_open: 1, consultant_per_day: 50, consultant_per_quarter: 50 });
  const P = '00000000-0000-0000-0000-0000000062a1', P2 = '00000000-0000-0000-0000-0000000062b1', W = '00000000-0000-0000-0000-0000000062f0';
  await q(`insert into auth.users (id) values ($1), ($2) on conflict do nothing`, [P, P2]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Band admin', true), ($2, 'Band player', false)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [P, P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 62', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6279')`, [W]);
  await q(`update public.world_params set num = 50 where world_id = $1 and key in ('consultant_per_day', 'consultant_per_quarter')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test6279', 'Band Air', 'QZ', 'DEL')`);
  await as(P2);
  const B = await one(`select public.found_airline('test6279', 'Plain Air', 'QY', 'BOM')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  for (let i = 0; i < 3; i++) await q(`select game.run_day($1)`, [W]);

  await as(P2);
  const pick = await err(`select public.consultant_start($1, 'top')`, [B]);
  const sp = await one(`select public.consultant_start($1)`, [B]);
  await as(null);
  ok('a player cannot pick the models; without a pick a report is written by the default band, with its turns, quotes and prices',
    /Only game admins/.test(pick) && sp.band === 'mid' && sp.models?.length === 1 && sp.models[0].id === 'anthropic:claude-sonnet-5-5'
    && sp.model === 'claude-sonnet-5-5' && sp.max_turns === 8 && sp.max_quotes === 2 && Number(sp.usd_mtok.in) === px.consultant_usd_mtok_in
    && (await one(`select band || ' ' || model from public.consultant_reports where id = $1`, [sp.report_id])) === 'mid anthropic:claude-sonnet-5-5',
    `${pick} · ${JSON.stringify({ ...sp, playbook: undefined, actions: undefined, lookups: undefined })}`);
  await q(`select public.consultant_finish($1, true, '{"summary": "ok"}', 100, 0, 10, 0.001, null)`, [sp.report_id]);

  await as(P);
  const sb = await one(`select public.consultant_start($1, 'budget')`, [A]);
  await as(null);
  ok('a game admin can pick the budget band: its models come in order, free first, with 4 turns and no quote that sells forward',
    sb.band === 'budget' && sb.models.map((m) => m.model).join() === bud.map((m) => m.model).join() && sb.models[0].provider === 'openrouter'
    && sb.models[0].free === true && sb.max_turns === 4 && sb.max_quotes === 0 && sb.wait_seconds === null,   // 0083: no 60-second wait (the owner, 16 Dec)
    JSON.stringify(sb.models));
  const slow = await one(`select public.consultant_lookup($1, 'rm_preview', '{}')`, [sb.report_id]);
  ok('the band\'s own number of quotes holds: none for the budget band', /No more quotes/.test(slow?.error ?? ''), JSON.stringify(slow));
  await q(`select public.consultant_finish($1, true, '{"summary": "ok"}', 100, 0, 10, 0, null, 'openrouter:cheap/flash-4')`, [sb.report_id]);
  ok('the report keeps the model that answered last (here the band\'s fallback)',
    (await one(`select model from public.consultant_reports where id = $1`, [sb.report_id])) === 'openrouter:cheap/flash-4');
  await as(P2);
  const setNo = await err(`select public.admin_set_band('budget')`);
  await as(P);
  const setEmpty = await err(`select public.admin_set_band('nothing')`);
  await q(`select public.admin_set_band('budget')`);
  const view = await one(`select public.ai_band()`);
  await q(`select public.admin_set_band('mid')`);
  await as(null);
  ok('only game admins set the default band and read the bands, and a band with no model cannot be the default',
    /Admins only/.test(setNo) && /has no models/.test(setEmpty) && view.find((b) => b.key === 'budget')?.default === true
    && view.find((b) => b.key === 'budget').models.length === 5 && view.find((b) => b.key === 'budget').models[0].fails === 1,
    `${setNo} · ${setEmpty}`);

  // ---------- the AI bill by provider ----------
  // an OpenRouter report: the cheap paid model; the trace's usage as the edge function records it (prompt less cached,
  // the cached part, nothing written to a cache, the completion); a look-up re-read in every later turn is paid in full
  await q(`update public.consultant_reports set cost_usd = 0.0021, tokens_in = 9000, tokens_out = 900 where id = $1`, [sb.report_id]);
  const res = (name, n) => ({ name, chars: n, content: 'x'.repeat(n) });
  await q(`select public.consultant_trace($1, $2)`, [sb.report_id, { fn_version: 7, turns: [
    { turn: 1, usage: { input_tokens: 3050, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 200 }, results: [res('brief', 300), res('actions', 100)] },
    { turn: 2, usage: { input_tokens: 4050, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 300 }, results: [res('chair', 200)] },
    { turn: 3, usage: { input_tokens: 4750, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 400 } }] }]);
  await as(P);
  await q('begin read only');
  const bill = await one(`select public.admin_ai_bill(7)`);
  await q('rollback');
  await as(null);
  const r = bill.reports.find((x) => x.model === 'openrouter:cheap/flash-4');
  const line = (w, n) => r?.lines.find((x) => x.what === w && x.turn === n);
  // the same token counts as the check of 0078 (the whole prompt grows 1000 then 700), so the same look-up tokens
  ok('a look-up\'s tokens are the growth of the whole prompt less the writing sent back, whatever the provider',
    line('brief', 1)?.tokens === 600 && line('actions', 1)?.tokens === 200 && line('chair', 2)?.tokens === 400, JSON.stringify(r?.lines));
  ok('through OpenRouter the playbook and each look-up are paid at the model\'s input price on every turn that sends them, and the writing at its output price',
    r.provider === 'openrouter' && r.band === 'budget' && Math.abs(line('brief', 1).usd - Math.round(600 * 0.14 * 2 / 1e6 * 1e4) / 1e4) < 1e-4
    && line('playbook and tools', 1).tokens === 3050 && Math.abs(line('playbook and tools', 1).usd - Math.round(3050 * 0.14 * 3 / 1e6 * 1e4) / 1e4) < 1e-4
    && Math.abs(line('the consultant\'s writing', 3).usd - Math.round(400 * 0.28 / 1e6 * 1e4) / 1e4) < 1e-4, JSON.stringify(r.lines));
  const m = bill.month.by_provider ?? {};
  const want = await one(`select jsonb_object_agg(p, u) from (select case when model like 'openrouter:%' then 'openrouter' else 'anthropic' end p, round(sum(cost_usd), 4) u
                            from public.consultant_reports where created_at >= date_trunc('month', now()) group by 1) z`);
  ok('the month shows what each provider cost', Math.abs((m.openrouter ?? -1) - 0.0021) < 1e-6 && Math.abs((m.anthropic ?? -1) - Number(want.anthropic)) < 1e-6
    && Math.abs(m.openrouter + m.anthropic - bill.month.spent_usd) < 1e-3, JSON.stringify({ month: bill.month, want }));
}
