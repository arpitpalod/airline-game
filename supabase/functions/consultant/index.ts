// The Claude consultant (spec 14.25, migration 0030). A player asks for a report on their own airline:
//  1. consultant_start runs as the player (their sign-in token): it checks the limits, charges the fee in game money and
//     hands back the model, the playbook and the model's prices.
//  2. The reply goes back at once with the report id; the report is written in the background (EdgeRuntime.waitUntil)
//     and the app polls consultant_reports.
//  3. Claude reads the airline's data through consultant_data (service role: the airline's own books and public market
//     data, never another airline's private data or any text a player wrote), in at most max_turns turns, then calls
//     submit_report. The report is checked and saved with consultant_finish; any failure refunds the fee.
// Actions in a report never run here: the player taps "Do it" in the app, which calls the usual public function.
// Every turn is kept for admins with consultant_trace (migration 0050): the API's answers as returned, each look-up result as
// sent, timings and errors. Headers and keys never go in it.
// Version 4 (migration 0065): the actions it may recommend are read from the game's register, not listed here.
// Version 5 (migration 0067): the look-up what_works_where is gone with the screen (no player reads that table any more).
// Version 6 (migration 0074): the look-ups come from the game's list; quotes that sell forward.
// Version 7 (migration 0079): bands of models. consultant_start hands over the band's models in order; each is tried in
// turn when the one before fails (no answer within the band's wait, an error, or a reply that cannot be used), so the
// budget band's free models fall back to each other and to a cheap paid one last. A model on OpenRouter is spoken to
// in OpenAI's format (the conversation is kept in Anthropic's and turned over for each call); its usage comes back with
// its cost in dollars. ai_model_seen marks every model answered or failed. {action: 'build_band'} (game admins) fetches
// OpenRouter's model list and benchmark list and has ai_band_build form the budget band by rule. OPENROUTER_API_KEY is
// a Supabase secret (set 14 Dec 2026).
// Version 8 (migration 0083): no clock. A model gets the band's wait if it has one, else as long as one run allows (the
// owner, 16 Dec 2026: "let's remove that 60 seconds cap on waiting"); a report goes on in fresh runs of this function
// (game.consultant_states, consultant_hold / consultant_resume, a one-time key) until it is done or consultant_max_minutes
// pass. {action: 'exam', world_id} (game admins): the consultant exam, one line of reports per firm. Deployed with JWT
// checks OFF from version 8: consultant_start, admin_exam_start and ai_band_can_build refuse anyone not signed in as
// they must be, and a hand-over ({action: 'continue'}) carries its own key.
// Deployed with verify_jwt on until version 7 (version 2 from 22 Nov 2026: registrations and route codes accepted, dropped actions kept;
// version 3 from 2 Dec 2026: the trace). ANTHROPIC_API_KEY is a Supabase secret; SUPABASE_URL, SUPABASE_ANON_KEY and
// SUPABASE_SERVICE_ROLE_KEY are provided by the platform. None of them is ever returned or logged.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2';

// Supabase's runtime keeps the function alive for background work; elsewhere (the local test) the promise just runs.
const later = (p: Promise<unknown>) =>
  (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(p);
const CLAUDE_URL = Deno.env.get('CONSULTANT_CLAUDE_URL') ?? 'https://api.anthropic.com/v1/messages';   // local test: a stub
const OR_URL = Deno.env.get('CONSULTANT_OPENROUTER_URL') ?? 'https://openrouter.ai/api/v1';             // local test: a stub

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

// A run of this function stops at 150 seconds on the Free plan. Since version 8 (migration 0083) a report is no longer cut
// to fit one run: before a step that might not fit in what the run has left, it is saved and a fresh run takes it over.
const WORKER_MS = Number(Deno.env.get('CONSULTANT_WORKER_MS') ?? 140_000);   // a run's time, less room to save and hand over
const CALL_MAX_MS = Math.min(110_000, WORKER_MS - 25_000);   // the longest one model may take: as long as one run allows
const LOOK_MS = Math.min(50_000, Math.round(WORKER_MS * 0.4));   // a turn's look-ups, a quote among them (45 s in the database)
const HOP_TEST = Deno.env.get('CONSULTANT_HOP_TEST') === '1';   // local test only: hand over before every turn but a run's first
const SELF_URL = Deno.env.get('CONSULTANT_SELF_URL') ?? `${Deno.env.get('SUPABASE_URL')}/functions/v1/consultant`;
const MAX_RESULT_CHARS = 40_000;
const FN_VERSION = 8;   // the tools below belong to this version: a trace names it, so its requests can be rebuilt

// What the consultant may ask comes from the game's list of look-ups (migration 0074, table consultant_lookups, handed
// over by consultant_start): the nine answers of consultant_data and the quotes. A look-up added to the list is
// offered without a change to this function. LOOKUPS and lookupTools below serve only a database from before 0074.
type LookupField = { name: string; type: string; optional?: boolean; note?: string };
type Lookup = { name: string; kind: string; slow?: boolean; does: string; fields: LookupField[]; max_chars?: number };
const LOOKUPS = ['actions', 'overview', 'selling', 'routes', 'route_weeks', 'chair', 'fleet', 'market', 'ops_preview'] as const;
// What the consultant may recommend comes from the game's register of what a player can do (migration 0065, table
// player_actions, handed over by consultant_start): each action with the fields it needs. Nothing is listed here, so an
// action added to the register is offered without a change to this function.
type Field = { name: string; arg: string; type: string; optional?: boolean; one_of?: string; values?: [string | number, string][];
               min?: number; max?: number; note?: string };
type Action = { fn: string; title: string; does: string; fields: Field[] };
const TAGS = ['Certain', 'Likely', 'Guessing'];

const lookupTools = [
  { name: 'actions', description: 'Every lever you may recommend: what it does, costs and brings, when it acts, and the fields it needs; and what else a player can do that you may only advise on in words. Call it first.', input_schema: { type: 'object', properties: {} } },
  { name: 'selling', description: 'How the airline sells: the price list or autopilot, overbooking and Saver closing with the evidence for each over the last four flown weeks, and for every route what its last four flown flight weeks earned of what the same seats could have earned with the market fully known, the gap by cause, travellers turned away, and any forecast set by hand.', input_schema: { type: 'object', properties: {} } },
  { name: 'chair', description: 'One of the airline\'s routes in full over its last four flown flight weeks: seats against rivals, travellers flown, turned away and connecting, earned of what it could, and the gap by cause.', input_schema: { type: 'object', properties: { route_id: { type: 'string' } }, required: ['route_id'] } },
  { name: 'overview', description: 'The airline: cash, debt, credit line, brand, on-time, last 28 days of revenue and costs by line, load, the last 4 quarters, its fleet-wide strategies, cost per seat-km of the industry, shocks now, fuel price and the rupee.', input_schema: { type: 'object', properties: {} } },
  { name: 'routes', description: 'Every open route of the airline, worst first: last 28 days of seats, passengers, load, turned away, revenue, flying and aircraft cost, result, average fare, its way of selling, share of the market\'s seats, and each rival\'s fare, round trips and seats.', input_schema: { type: 'object', properties: {} } },
  { name: 'route_weeks', description: 'One of the airline\'s routes week by week: 6 flown weeks and 8 on sale (seats, sold, fares now, turned away).', input_schema: { type: 'object', properties: { route_id: { type: 'string' } }, required: ['route_id'] } },
  { name: 'fleet', description: 'Every aircraft: type, base, status, arrival week, age, seats, routes and round trips, block hours last week against its flying day, result last week.', input_schema: { type: 'object', properties: {} } },
  { name: 'market', description: 'A market between two airports (IATA codes): distance, reference fare, the airlines flying it with fares and seats, and the airline\'s own route studies of it.', input_schema: { type: 'object', properties: { a: { type: 'string' }, b: { type: 'string' } }, required: ['a', 'b'] } },
  { name: 'ops_preview', description: 'What each fuel hedge, dollar hedge, maintenance strategy and operating style would cost or save this airline.', input_schema: { type: 'object', properties: {} } },
];

// One property per field name across the register's actions (a name means the same thing wherever it is used).
function fieldProps(actions: Action[]) {
  const props: Record<string, unknown> = {};
  for (const a of actions) for (const f of a.fields) {
    if (props[f.name]) continue;
    const says = (f.values ?? []).map((v) => `${v[0]}: ${v[1]}`).join('; ');
    props[f.name] = f.type === 'enum' ? { type: typeof f.values?.[0]?.[0] === 'number' ? 'number' : 'string', enum: (f.values ?? []).map((v) => v[0]), description: says }
      : f.type === 'int' ? { type: 'integer', minimum: f.min, maximum: f.max, description: f.note }
      : f.type === 'number' || f.type === 'inr' ? { type: 'number', minimum: f.min, maximum: f.max, description: f.note }
      : f.type === 'bool' ? { type: 'boolean' }
      : f.type === 'weeks' ? { type: 'array', items: { type: 'integer' }, minItems: f.min ?? 1, maxItems: f.max ?? 12, description: f.note }
      : { type: 'string', description: f.note ?? (f.type === 'airport' ? 'IATA code' : f.type === 'route' ? 'A route_id from the look-ups' : f.type === 'aircraft' ? 'An aircraft_id from the look-ups' : undefined) };
  }
  return props;
}

// One tool per row of the list: its plain line as the description, its fields as the input.
const lookupToolsFrom = (list: Lookup[]) => list.map((l) => ({
  name: l.name, description: l.does,
  input_schema: {
    type: 'object',
    properties: Object.fromEntries((l.fields ?? []).map((f) => [f.name,
      f.type === 'int' ? { type: 'integer', description: f.note }
      : f.type === 'ints' ? { type: 'array', items: { type: 'integer' }, description: f.note }
      : f.type === 'json' ? { description: f.note }
      : { type: 'string', description: f.note }])),
    required: (l.fields ?? []).filter((f) => !f.optional).map((f) => f.name),
  },
}));

const toolsFor = (actions: Action[], list: Lookup[] | null) => [
  ...(list ? lookupToolsFrom(list) : lookupTools),
  {
    name: 'submit_report',
    description: 'Hand in the finished report. Call once, at the end.',
    input_schema: {
      type: 'object',
      properties: {
        summary: { type: 'string', description: 'Two or three plain sentences: how the airline is doing and the one thing that matters most.' },
        problems: {
          type: 'array', minItems: 1, maxItems: 3,
          items: { type: 'object', required: ['title', 'evidence', 'tag'], properties: {
            title: { type: 'string', description: 'The problem in a few words' },
            evidence: { type: 'string', description: 'The numbers from the look-ups that show it, and why it matters' },
            tag: { type: 'string', enum: TAGS } } },
        },
        actions: {
          type: 'array', maxItems: 3,
          items: { type: 'object', required: ['title', 'fn', 'why', 'effect', 'risk', 'tag'], properties: {
            title: { type: 'string', description: 'What to do, in a few words' },
            fn: { type: 'string', enum: actions.length ? actions.map((a) => a.fn) : undefined, description: actions.map((a) => `${a.fn}: ${a.title}`).join('; ') },
            ...fieldProps(actions),
            why: { type: 'string' },
            effect: { type: 'string', description: 'What it should change, in rupees a week, as a range' },
            risk: { type: 'string', description: 'What could go wrong' },
            tag: { type: 'string', enum: TAGS } } },
        },
        missing: { type: 'string', description: 'Data that was missing, and the route study or wait that would answer it' },
      },
      required: ['summary', 'problems', 'actions'],
    },
  },
];

// 'a, b, c and d'
const said = (x: string[]) => (x.length > 1 ? `${x.slice(0, -1).join(', ')} and ${x[x.length - 1]}` : x[0] ?? '');

type Usage = { input_tokens?: number; output_tokens?: number; cache_creation_input_tokens?: number; cache_read_input_tokens?: number };
type Block = { type: string; id?: string; name?: string; input?: Record<string, unknown>; text?: string };
type Prices = { in: number; cache_write: number; cache_read: number; out: number };
type Model = { id: string; provider: string; model: string; name?: string; free?: boolean; usd_mtok: Prices };   // 0079
type Start = { report_id: string; model: string; playbook: string; max_turns: number; actions?: Action[];
               lookups?: Lookup[]; opening?: { ask: string; read_first: string[] }; max_quotes?: number;   // 0074
               band?: string; models?: Model[]; wait_seconds?: number | null;   // 0079
               max_minutes?: number;   // 0083
               usd_mtok: Prices };
// What one call to a model gives back, whatever its provider: Anthropic's shape, with OpenRouter's cost where it sends one
type Reply = { id?: string; stop_reason?: string; usage: Usage; content: Block[]; cost_usd?: number };
class Unusable extends Error {}   // the model answered, but nothing in it can be used: the next model is tried

Deno.serve(async (req) => {
  const t0 = Date.now();   // this run's 150 seconds start now
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return reply(405, { error: 'Use POST' });
  const auth = req.headers.get('Authorization') ?? '';
  let input: { airline_id?: string; band?: string; action?: string; report_id?: string; hop?: number; key?: string; world_id?: string };
  try { input = await req.json(); } catch { return reply(400, { error: 'Send the airline' }); }
  const url = Deno.env.get('SUPABASE_URL')!;
  const asPlayer = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: auth } }, auth: { persistSession: false, autoRefreshToken: false },
  });
  const server = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } });

  // 0083: a report going on in a fresh run. Only the run that saved it holds the key, and the key works once.
  if (input.action === 'continue') {
    const id = String(input.report_id ?? ''), key = String(input.key ?? ''), hop = Number(input.hop);
    if (!UUID.test(id) || !/^[0-9a-f]{64}$/.test(key) || !Number.isInteger(hop)) return reply(400, { error: 'Nothing to go on with' });
    const { data, error } = await server.rpc('consultant_resume', { p_report: id, p_hop: hop, p_key_hash: await sha256(key) });
    if (error || !data) return reply(404, { error: 'Nothing to go on with' });
    later(run(server, data as State, t0));
    return reply(202, { ok: true });
  }
  // the checks below need a signed-in player or admin: the database refuses anyone else (JWT checks are off since 0083)
  if (input.action === 'build_band') return await buildBand(asPlayer, server);   // 0079, game admins
  if (!Deno.env.get('ANTHROPIC_API_KEY')) return reply(503, { error: 'The consultant is not set up yet' });
  if (input.action === 'exam') {   // 0083: game admins; the world must be paused
    const world = String(input.world_id ?? '');
    if (!UUID.test(world)) return reply(400, { error: 'Send the world' });
    const { data, error } = await asPlayer.rpc('admin_exam_start', { p_world: world });
    if (error) return reply(400, { error: error.message });
    const ex = data as { exam_id: string; firms: string[]; airlines: number };
    // one line of reports per firm, so no firm waits for another and no provider gets them all at once
    later(Promise.all(ex.firms.map((f) => examNext(server, ex.exam_id, f))));
    return reply(202, ex);
  }
  const airline = String(input.airline_id ?? '');
  if (!UUID.test(airline)) return reply(400, { error: 'Send the airline' });

  const band = typeof input.band === 'string' && /^[a-z_]{1,20}$/.test(input.band) ? input.band : null;   // 0079: admins only (checked by the database)
  const { data, error } = await asPlayer.rpc('consultant_start', band ? { p_airline: airline, p_band: band } : { p_airline: airline });
  if (error) return reply(400, { error: error.message });
  const start = data as Start;
  if (start.models?.some((m) => m.provider === 'openrouter') && !Deno.env.get('OPENROUTER_API_KEY')) {
    await server.rpc('consultant_finish', { p_report: start.report_id, p_ok: false, p_report_json: null, p_tokens_in: 0, p_tokens_cached: 0,
      p_tokens_out: 0, p_cost_usd: 0, p_error: 'OpenRouter is not set up yet' });
    return reply(503, { error: 'OpenRouter is not set up yet' });
  }
  later(run(server, newState(start), t0));
  return reply(202, { report_id: start.report_id });
});

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const hex = (b: Uint8Array) => [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
const sha256 = async (t: string) => hex(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t))));

type Used = { in: number; cw: number; cr: number; out: number };
type Trace = Record<string, unknown> & { turns: Turn[]; runs: Record<string, unknown>[]; end: unknown };
type Turn = Record<string, unknown> & { results?: Record<string, unknown>[] };
// Everything a report needs to go on in another run of this function (0083), kept in game.consultant_states between runs
type State = {
  s: Start; t0: number; hop: number; turn: number; at: number; used: Used; costUsd: number;
  messages: Msg[]; pending: Block[] | null;   // the look-ups the last turn asked for and that have not run yet
  seen: string[]; alias: [string, string][]; looked: string[]; trace: Trace;
  exam: { exam_id: string; firm: string } | null;
};

function newState(s: Start, exam: State['exam'] = null): State {
  const opening = `${s.opening?.ask ?? "Write this week's report for the airline."} You have at most ${s.max_turns} turns; call several look-ups in one turn where you can. Start with ${said(s.opening?.read_first ?? ['actions', 'overview', 'selling', 'routes'])}, then look deeper where the problems are, then call submit_report with three problems and up to three actions the player can take now. An action names its route or aircraft by the route_id or aircraft_id from the look-ups.`;
  const models = modelsOf(s);
  return {
    s, t0: Date.now(), hop: 0, turn: 0, at: 0, used: { in: 0, cw: 0, cr: 0, out: 0 }, costUsd: 0,
    messages: [{ role: 'user', content: opening }], pending: null, seen: [], alias: [], looked: [], exam,
    // the whole conversation, for admins (migration 0050): saved after every turn, so a report that dies part-way shows how far it got
    trace: { fn_version: FN_VERSION, model: s.model, band: s.band ?? null, models: models.map((m) => m.id), max_turns: s.max_turns,
             started_at: new Date().toISOString(), opening, exam: exam ?? undefined, turns: [], runs: [], end: null },
  };
}
// the band's models in order (0079); before it, the one model the report was started with
const modelsOf = (s: Start): Model[] => s.models?.length ? s.models : [{ id: `anthropic:${s.model}`, provider: 'anthropic', model: s.model, usd_mtok: s.usd_mtok }];

// Saves the report as it stands and hands it to a fresh run of this function (0083), with a key that works once
async function handover(db: SupabaseClient, st: State) {
  const key = hex(crypto.getRandomValues(new Uint8Array(32)));
  st.hop += 1;
  const { error } = await db.rpc('consultant_hold', { p_report: st.s.report_id, p_hop: st.hop, p_key_hash: await sha256(key), p_state: st });
  if (error) throw new Error(`The report could not be saved to go on: ${error.message}`.slice(0, 300));
  const r = await fetch(SELF_URL, { method: 'POST', headers: { 'Content-Type': 'application/json' },
                                    body: JSON.stringify({ action: 'continue', report_id: st.s.report_id, hop: st.hop, key }) });
  await r.body?.cancel();
  if (!r.ok) throw new Error(`The next run did not start (${r.status})`);
}

// The exam (0083): the next report this firm writes, each in a fresh run of its own; none left, nothing to do
async function examNext(db: SupabaseClient, exam: string, firm: string) {
  try {
    const { data, error } = await db.rpc('consultant_exam_open', { p_exam: exam, p_firm: firm });
    if (error || !data) return;
    await handover(db, newState(data as Start, { exam_id: exam, firm }));
  } catch { /* the scorer moves the exam on once its reports go quiet */ }
}

// The report from where it stands, in this run of the function. It hands over to a fresh run before a model call or a
// turn's look-ups that might not fit in what this run has left, so a report has no clock but consultant_max_minutes.
async function run(db: SupabaseClient, st: State, w0: number) {
  const s = st.s, models = modelsOf(s), at = { i: st.at }, used = st.used;
  const left = () => w0 + WORKER_MS - Date.now();
  const maxMs = Number(s.max_minutes ?? 30) * 60_000;
  // without quotes in its band, a quote that sells forward is not offered at all (0079)
  const list = s.lookups?.length ? s.lookups.filter((l) => !(l.slow && s.max_quotes === 0)) : null;   // none before 0074
  const byName = new Map((list ?? []).map((l) => [l.name, l]));
  const actions = s.actions ?? [], tools = toolsFor(actions, list);   // from the register; none before migration 0065
  const seen = new Set<string>(st.seen);   // every id the consultant was shown: actions may only use these
  const alias = new Map<string, string>(st.alias);   // registrations and route codes it was shown, to the ids they stand for
  const trace = st.trace;
  trace.runs.push({ hop: st.hop, at_ms: Date.now() - st.t0 });
  const secs = () => Math.round((Date.now() - st.t0) / 1000);
  const save = async () => {   // never lets a failed save stop the report
    try { await db.rpc('consultant_trace', { p_report: s.report_id, p_trace: trace }); } catch { /* the report matters more */ }
  };
  const finish = async (ok: boolean, report: unknown, err: string | null) => {
    await db.rpc('consultant_finish', {
      p_report: s.report_id, p_ok: ok, p_report_json: report, p_tokens_in: used.in + used.cw, p_tokens_cached: used.cr,
      p_tokens_out: used.out, p_cost_usd: Number(st.costUsd.toFixed(6)), p_error: err,
      ...(s.models?.length ? { p_model: models[Math.min(at.i, models.length - 1)].id } : {}),
    });
    if (st.exam) await examNext(db, st.exam.exam_id, st.exam.firm);   // 0083: this firm's next exam report
  };
  const hold = async () => {
    st.at = at.i; st.seen = [...seen]; st.alias = [...alias];
    await save();
    await handover(db, st);
  };
  let did = false;   // anything done in this run: a fresh run always gets one step, so it can never hand over for nothing
  try {
    for (;;) {
      if (st.pending) {   // the look-ups the last turn asked for
        if (did && left() < LOOK_MS) return await hold();
        const tt = trace.turns[trace.turns.length - 1];
        st.messages.push({ role: 'user', content: await lookups(db, s, st, tt, list, byName, seen, alias, maxMs) });
        st.pending = null; did = true;
        await save();
      }
      if (st.turn >= s.max_turns) {
        trace.end = { ok: false, error: 'No report after the most turns', seconds: secs() };
        await save(); await finish(false, null, 'No report after the most turns'); return;
      }
      if (did && (left() < CALL_MAX_MS + 5_000 || HOP_TEST)) return await hold();
      const force = st.turn === s.max_turns - 1 || Date.now() - st.t0 > maxMs;
      const tt: Turn = { turn: st.turn + 1, at_ms: Date.now() - st.t0, run: st.hop, forced: force, attempts: [] };
      trace.turns.push(tt);
      const res = await ask(db, s, models, at, tools, st.messages, force, w0, tt.attempts as Record<string, unknown>[]);
      did = true;
      if (res === 'hold') { tt.handed_over = true; return await hold(); }
      st.turn += 1;
      const u = res.usage;
      used.in += u.input_tokens ?? 0; used.cw += u.cache_creation_input_tokens ?? 0;
      used.cr += u.cache_read_input_tokens ?? 0; used.out += u.output_tokens ?? 0;
      const px = models[at.i].usd_mtok;
      st.costUsd += res.cost_usd ?? ((u.input_tokens ?? 0) * px.in + (u.cache_creation_input_tokens ?? 0) * px.cache_write
                                     + (u.cache_read_input_tokens ?? 0) * px.cache_read + (u.output_tokens ?? 0) * px.out) / 1e6;
      const blocks = res.content;
      Object.assign(tt, { ms: Date.now() - st.t0 - (tt.at_ms as number), model: models[at.i].id, id: res.id, stop_reason: res.stop_reason,
                          usage: res.usage, cost_usd: res.cost_usd ?? null, content: structuredClone(blocks) });
      const done = blocks.find((b) => b.type === 'tool_use' && b.name === 'submit_report');
      if (done) {
        const report = check(done.input ?? {}, seen, alias, actions);
        trace.end = { ok: true, seconds: secs(), runs: st.hop + 1 };
        await save();
        await finish(true, { ...report, turns: st.turn, looked_up: st.looked, seconds: secs(), runs: st.hop + 1 }, null);
        return;
      }
      st.messages.push({ role: 'assistant', content: blocks });
      const calls = blocks.filter((b) => b.type === 'tool_use');
      if (calls.length === 0) {
        tt.nudge = 'Now call submit_report.';
        st.messages.push({ role: 'user', content: 'Now call submit_report.' }); await save(); continue;
      }
      st.pending = calls;
    }
  } catch (e) {
    trace.end = { ok: false, error: (e as Error).message.slice(0, 2000), stack: String((e as Error).stack ?? '').slice(0, 2000), seconds: secs() };
    await save();
    try { await finish(false, null, (e as Error).message.slice(0, 300)); } catch { /* the stall rule gives the fee back */ }
  }
}

// One turn's look-ups, all at once; the answers as the model is sent them
async function lookups(db: SupabaseClient, s: Start, st: State, tt: Turn, list: Lookup[] | null, byName: Map<string, Lookup>,
                       seen: Set<string>, alias: Map<string, string>, maxMs: number) {
  tt.results = [];
  const results = await Promise.all((st.pending ?? []).map(async (c) => {
    let out: string;
    const r: Record<string, unknown> = { tool_use_id: c.id, name: c.name, input: c.input ?? {} };
    tt.results!.push(r);
    const t1 = Date.now();
    const row = byName.get(c.name ?? '');
    if (list ? !row : !(LOOKUPS as readonly string[]).includes(c.name ?? '')) out = JSON.stringify({ error: 'Unknown look-up' });
    else if (row?.slow && Date.now() - st.t0 > maxMs) out = JSON.stringify({ error: 'No time left in this report for a quote that sells forward: advise from what you have' });
    else {
      st.looked.push(c.name!);
      const { data, error } = list
        ? await db.rpc('consultant_lookup', { p_report: s.report_id, p_name: c.name, p_args: c.input ?? {} })
        : await db.rpc('consultant_data', { p_report: s.report_id, p_tool: c.name, p_args: c.input ?? {} });
      if (error) r.error = `${error.code ?? ''} ${error.message ?? ''}`.trim().slice(0, 500);
      out = error ? JSON.stringify({ error: 'That look-up failed' }) : JSON.stringify(data);
      for (const m of out.matchAll(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g)) seen.add(m[0]);
      for (const m of out.matchAll(/"(?:from|to|a|b)":"([A-Z]{3})"/g)) seen.add(m[1]);
      const rows = Array.isArray(data) ? data : c.name === 'selling' && Array.isArray((data as Record<string, unknown>)?.routes) ? (data as Record<string, unknown>).routes : [];
      if (!error) for (const x of rows as Record<string, unknown>[]) {
        if (c.name === 'fleet' && x.reg && x.aircraft_id) alias.set(String(x.reg).toUpperCase(), String(x.aircraft_id));
        if ((c.name === 'routes' || c.name === 'selling') && x.from && x.to && x.route_id) {
          alias.set(`${x.from}-${x.to}`, String(x.route_id)); alias.set(`${x.to}-${x.from}`, String(x.route_id));
        }
      }
      r.chars = out.length;
      const most = Math.min(MAX_RESULT_CHARS, row?.max_chars ?? MAX_RESULT_CHARS);
      if (out.length > most) { out = out.slice(0, most) + ' …(cut: too long)'; r.cut = true; }
    }
    r.ms = Date.now() - t1;
    r.content = out;   // exactly what the model was sent
    return { type: 'tool_result', tool_use_id: c.id, content: out } as Record<string, unknown>;
  }));
  // cache everything up to here, so the next turn reads it from the cache
  results[results.length - 1].cache_control = { type: 'ephemeral' };
  return results;
}

// One turn: the band's models in order from the one now writing, each a fallback for the one before (0079). A model that
// fails is marked and the report stays with the next; the last one's failure ends the report. Every model gets its whole
// time (the band's wait, or as long as one run allows: the owner, 16 Dec 2026, no 60 seconds): where this run has less
// left, the turn goes to a fresh run ('hold') with the same model.
async function ask(db: SupabaseClient, s: Start, models: Model[], at: { i: number }, tools: Tool[], messages: Msg[], force: boolean,
                   w0: number, attempts: Record<string, unknown>[]): Promise<Reply | 'hold'> {
  const ms = Math.min(s.wait_seconds ? s.wait_seconds * 1_000 : CALL_MAX_MS, CALL_MAX_MS);
  for (;; at.i++) {
    const m = models[at.i], last = at.i >= models.length - 1;
    if (w0 + WORKER_MS - Date.now() - 3_000 < ms) return 'hold';
    try {
      const r = m.provider === 'openrouter'
        ? await openrouter(s, m, tools, messages, force, ms, attempts)
        : await claude(s, m, tools, messages, force, ms, attempts);
      if (m.provider === 'openrouter' && force && !r.content.some((b) => b.type === 'tool_use' && b.name === 'submit_report'))
        throw new Unusable('no report when one was asked for');
      if (m.provider === 'openrouter' && r.content.length === 0) throw new Unusable('an empty reply');
      if (s.models?.length) await seen(db, m.id, true);
      return r;
    } catch (e) {
      const why = `${e instanceof Unusable ? 'unusable: ' : ''}${(e as Error).name === 'TimeoutError' ? `no answer within ${Math.round(ms / 1000)} seconds` : (e as Error).message}`.slice(0, 300);
      if (s.models?.length) await seen(db, m.id, false, why);
      if (last) throw new Error(models.length > 1 ? `Every model in the band failed; the last: ${why}` : why);
      attempts.push({ fallback: `${m.id} failed (${why}); next ${models[at.i + 1].id}` });
    }
  }
}

const seen = async (db: SupabaseClient, id: string, ok: boolean, error?: string) => {
  try { await db.rpc('ai_model_seen', { p_id: id, p_ok: ok, p_error: error ?? null }); } catch { /* the report matters more */ }
};

type Tool = { name: string; description: string; input_schema: unknown };
type Msg = { role: string; content: unknown };

// attempts: every call to the API this turn, with its status, time and any error, for the trace
async function claude(s: Start, m: Model, tools: Tool[], messages: Msg[], force: boolean, msLeft: number, attempts: Record<string, unknown>[] = []): Promise<Reply> {
  if (msLeft < 5_000) throw new Error('Out of time');
  const until = Date.now() + msLeft;   // a second try after a busy answer shares the same time
  // only the latest tool results keep a cache mark (the API allows four)
  for (const x of messages.slice(0, -1) as { content: unknown }[])
    if (Array.isArray(x.content)) for (const b of x.content as Record<string, unknown>[]) delete b.cache_control;
  const body = JSON.stringify({
    model: m.model, max_tokens: 4096,
    system: [{ type: 'text', text: s.playbook, cache_control: { type: 'ephemeral' } }],
    tools, tool_choice: force ? { type: 'tool', name: 'submit_report' } : { type: 'auto' },
    messages,
  });
  for (let attempt = 0; ; attempt++) {
    const t = Date.now();
    const a: Record<string, unknown> = { attempt: attempt + 1, model: m.id, bytes_sent: body.length };
    attempts.push(a);
    let r: Response;
    try {
      r = await fetch(CLAUDE_URL, {
        method: 'POST', body, signal: AbortSignal.timeout(Math.max(1_000, until - Date.now() - 2_000)),
        headers: { 'x-api-key': Deno.env.get('ANTHROPIC_API_KEY')!, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
      });
    } catch (e) {   // no answer at all: timed out or the network failed
      Object.assign(a, { ms: Date.now() - t, error: `${(e as Error).name}: ${(e as Error).message}`.slice(0, 500) });
      throw e;
    }
    a.status = r.status; a.request_id = r.headers.get('request-id');
    if (r.ok) { const j = await r.json(); a.ms = Date.now() - t; return j; }
    const j = await r.json().catch(() => ({}));
    Object.assign(a, { ms: Date.now() - t, error_type: j?.error?.type ?? null, error_message: String(j?.error?.message ?? '').slice(0, 1000) });
    const busy = r.status === 429 || r.status === 529 || r.status >= 500;
    if (busy && attempt === 0 && until - Date.now() > 30_000) { await new Promise((ok) => setTimeout(ok, 3_000)); continue; }
    throw new Error(`Claude answered ${r.status}${j?.error?.type ? ` (${j.error.type})` : ''}`);
  }
}

// A model on OpenRouter, in OpenAI's format: the playbook as the system message, each look-up as a function, the
// look-ups' answers as tool messages. Its reply is turned back into Anthropic's blocks; usage as Anthropic counts it
// (fresh tokens, cached tokens, written), with OpenRouter's own cost in dollars.
async function openrouter(s: Start, m: Model, tools: Tool[], messages: Msg[], force: boolean, ms: number, attempts: Record<string, unknown>[]): Promise<Reply> {
  const body = JSON.stringify({
    model: m.model, max_tokens: 4096,
    messages: toOpenAI(s.playbook, messages),
    tools: tools.map((t) => ({ type: 'function', function: { name: t.name, description: t.description, parameters: t.input_schema } })),
    tool_choice: force ? { type: 'function', function: { name: 'submit_report' } } : 'auto',
    provider: { require_parameters: true },   // only hosts that take tools and the forced choice
    usage: { include: true },
  });
  const t = Date.now();
  const a: Record<string, unknown> = { attempt: 1, model: m.id, bytes_sent: body.length };
  attempts.push(a);
  let r: Response;
  try {
    r = await fetch(`${OR_URL}/chat/completions`, {
      method: 'POST', body, signal: AbortSignal.timeout(Math.max(1_000, ms - 1_000)),
      headers: { Authorization: `Bearer ${Deno.env.get('OPENROUTER_API_KEY')}`, 'content-type': 'application/json',
                 'HTTP-Referer': 'https://arpitpalod.github.io/airline-game/', 'X-Title': 'Airline game consultant' },
    });
  } catch (e) {
    Object.assign(a, { ms: Date.now() - t, error: `${(e as Error).name}: ${(e as Error).message}`.slice(0, 500) });
    throw new Error((e as Error).name === 'TimeoutError' ? `no answer within ${Math.round(ms / 1000)} seconds` : (e as Error).message);
  }
  a.status = r.status;
  const j = await r.json().catch(() => ({}));
  a.ms = Date.now() - t;
  if (!r.ok || j?.error) {
    Object.assign(a, { error_message: String(j?.error?.message ?? '').slice(0, 1000), error_code: j?.error?.code ?? null });
    throw new Error(`OpenRouter answered ${j?.error?.code ?? r.status}${j?.error?.message ? `: ${String(j.error.message).slice(0, 200)}` : ''}`);
  }
  const c = j?.choices?.[0], msg = c?.message;
  if (!msg) throw new Unusable('no message in the reply');
  a.provider_host = j?.provider ?? null;
  const content: Block[] = [];
  if (typeof msg.content === 'string' && msg.content.trim()) content.push({ type: 'text', text: msg.content });
  for (const [i, tc] of ((msg.tool_calls ?? []) as { id?: string; function?: { name?: string; arguments?: string } }[]).entries()) {
    let input: Record<string, unknown>;
    try { input = JSON.parse(tc.function?.arguments || '{}'); } catch { throw new Unusable(`arguments for ${tc.function?.name} were not JSON`); }
    if (!tc.function?.name) throw new Unusable('a call without a name');
    content.push({ type: 'tool_use', id: tc.id || `call_${Date.now()}_${i}`, name: tc.function.name, input: input ?? {} });
  }
  const u = j?.usage ?? {}, cached = Number(u?.prompt_tokens_details?.cached_tokens ?? 0);
  return { id: j?.id, stop_reason: c?.finish_reason,
           usage: { input_tokens: Math.max(0, Number(u.prompt_tokens ?? 0) - cached), cache_creation_input_tokens: 0,
                    cache_read_input_tokens: cached, output_tokens: Number(u.completion_tokens ?? 0) },
           cost_usd: typeof u.cost === 'number' ? u.cost : undefined, content };
}

// The conversation as kept (Anthropic's messages) in OpenAI's format
function toOpenAI(system: string, messages: Msg[]) {
  const out: Record<string, unknown>[] = [{ role: 'system', content: system }];
  for (const m of messages) {
    if (typeof m.content === 'string') { out.push({ role: m.role, content: m.content }); continue; }
    const blocks = (m.content ?? []) as Record<string, unknown>[];
    if (m.role === 'assistant') {
      const text = blocks.filter((b) => b.type === 'text').map((b) => b.text).join('\n');
      const calls = blocks.filter((b) => b.type === 'tool_use')
        .map((b) => ({ id: b.id, type: 'function', function: { name: b.name, arguments: JSON.stringify(b.input ?? {}) } }));
      out.push({ role: 'assistant', content: text || null, ...(calls.length ? { tool_calls: calls } : {}) });
    } else {
      for (const b of blocks) {
        if (b.type === 'tool_result') out.push({ role: 'tool', tool_call_id: b.tool_use_id, content: String(b.content ?? '') });
        else if (b.type === 'text') out.push({ role: 'user', content: String(b.text ?? '') });
      }
    }
  }
  return out;
}

// The budget band, built from OpenRouter's own lists by the game's rule (0079): game admins only. Only the fields the
// rule reads are passed on (the lists are long).
async function buildBand(asPlayer: SupabaseClient, server: SupabaseClient) {
  const key = Deno.env.get('OPENROUTER_API_KEY');
  if (!key) return reply(503, { error: 'OpenRouter is not set up yet' });
  const { error: no } = await asPlayer.rpc('ai_band_can_build');
  if (no) return reply(403, { error: no.message });
  const get = async (path: string) => {
    const r = await fetch(`${OR_URL}${path}`, { headers: { Authorization: `Bearer ${key}` }, signal: AbortSignal.timeout(30_000) });
    if (!r.ok) throw new Error(`OpenRouter answered ${r.status} for ${path.split('?')[0]}`);
    const j = await r.json();
    return (Array.isArray(j) ? j : Array.isArray(j?.data) ? j.data : []) as Record<string, unknown>[];
  };
  try {
    const [models, bench] = await Promise.all([get('/models'), get('/benchmarks?source=artificial-analysis')]);
    const pick = (x: Record<string, unknown>, keys: string[]) => Object.fromEntries(keys.filter((k) => k in x).map((k) => [k, x[k]]));
    const { data, error } = await server.rpc('ai_band_build', {
      p_models: models.map((m) => pick(m, ['id', 'name', 'pricing', 'context_length', 'supported_parameters'])),
      p_bench: bench.map((b) => pick(b, ['model_permaslug', 'display_name', 'intelligence_index', 'agentic_index', 'coding_index'])),
    });
    if (error) return reply(500, { error: error.message });
    return reply(200, { ...(data as Record<string, unknown>), models_listed: models.length, benchmarks_listed: bench.length });
  } catch (e) {
    return reply(502, { error: (e as Error).message.slice(0, 300) });
  }
}

// Keep only what the app can show and run: 3 problems, up to 3 actions with the fields their function needs and ids the
// consultant was actually shown (a registration or route code it was shown is turned into its id). Anything else is
// dropped, never trusted, and listed with the reason under `dropped` (shown to admins) so the playbook can be fixed.
function check(x: Record<string, unknown>, seen: Set<string>, alias: Map<string, string>, offered: Action[]) {
  const str = (v: unknown, n = 1200) => (typeof v === 'string' ? v.slice(0, n) : '');
  const tag = (v: unknown) => (TAGS.includes(v as string) ? v as string : 'Guessing');
  const list = (v: unknown): Record<string, unknown>[] => {   // models sometimes send an array as a JSON string
    if (typeof v === 'string') { try { v = JSON.parse(v); } catch { return []; } }
    return Array.isArray(v) ? v.filter((e) => e && typeof e === 'object') : [];
  };
  const problems = list(x.problems).slice(0, 3).map((p) =>
    ({ title: str(p.title, 120), evidence: str(p.evidence), tag: tag(p.tag) })).filter((p) => p.title);
  const dropped: { title: string; fn: string; reason: string }[] = [];
  const actions = list(x.actions).slice(0, 3).flatMap((a) => {
    const fn = String(a.fn ?? ''), act = offered.find((o) => o.fn === fn);
    const drop = (reason: string) => { dropped.push({ title: str(a.title, 120), fn: fn.slice(0, 40), reason }); return []; };
    if (!act) return drop('not one of the actions the app can run');
    const args: Record<string, unknown> = {};
    for (const f of act.fields) {
      let v = a[f.name];
      if (v === undefined || v === null || v === '') { if (f.optional) continue; return drop(`no ${f.name}`); }
      const shown = String(a[f.name]).slice(0, 40);
      if (f.type === 'airport') {
        v = String(v).trim().toUpperCase();
        if (!/^[A-Z]{3}$/.test(v as string)) return drop(`${f.name} ${shown} is not an airport code`);
      } else if (f.type === 'route' || f.type === 'aircraft') {
        const key = String(v).trim().toUpperCase().replace(/[–— ]/g, '-');
        if (!seen.has(String(v))) v = alias.get(key) ?? v;
        if (!seen.has(String(v))) return drop(`${f.name} ${shown} was not in the look-ups`);
      } else if (f.type === 'enum') {
        const hit = (f.values ?? []).find((o) => String(o[0]) === String(v));
        if (!hit) return drop(`${f.name} ${shown} is not one of its choices`);
        v = hit[0];
      } else if (f.type === 'int' || f.type === 'number' || f.type === 'inr') {
        const n = typeof v === 'number' ? v : Number(v);
        if (!Number.isFinite(n) || (f.type === 'int' && !Number.isInteger(n)) || (f.min !== undefined && n < f.min) || (f.max !== undefined && n > f.max))
          return drop(`${f.name} ${shown} is not a number it can take`);
        v = n;
      } else if (f.type === 'bool') {
        if (v !== true && v !== false && v !== 'true' && v !== 'false') return drop(`${f.name} ${shown} is not yes or no`);
        v = v === true || v === 'true';
      } else if (f.type === 'weeks') {
        let w: unknown = v;
        if (typeof w === 'string') { try { w = JSON.parse(w); } catch { w = null; } }
        const ws = Array.isArray(w) ? [...new Set(w.map(Number))].sort((p, q) => p - q) : [];
        if (ws.length < (f.min ?? 1) || ws.length > (f.max ?? 12) || !ws.every((n) => Number.isInteger(n) && n > 0))
          return drop(`${f.name} ${shown} is not a list of flight weeks`);
        v = ws;
      } else v = str(v, 60);
      args[f.name] = v;
    }
    for (const g of new Set(act.fields.map((f) => f.one_of).filter(Boolean)))   // "give at least one of these"
      if (!act.fields.some((f) => f.one_of === g && args[f.name] !== undefined)) return drop(`none of ${act.fields.filter((f) => f.one_of === g).map((f) => f.name).join(', ')}`);
    return [{ title: str(a.title, 120), fn, args, why: str(a.why), effect: str(a.effect, 300), risk: str(a.risk, 600), tag: tag(a.tag) }];
  });
  if (problems.length === 0) throw new Error('The report had no problems in it');
  if (actions.length === 0 && dropped.length === 0 && x.actions !== undefined && list(x.actions).length === 0)
    dropped.push({ title: '', fn: '', reason: `actions came as ${Array.isArray(x.actions) ? 'an empty list' : typeof x.actions}` });
  return { summary: str(x.summary, 800), problems, actions, missing: str(x.missing, 600) || null, dropped };
}
