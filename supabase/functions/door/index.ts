// The consultant's door (spec section 25, stage 2; migration 0075): an MCP server. A consultant outside the game (the
// owner's own Claude app, the Claude API's MCP connector, any MCP client) reads ONE airline through it.
//  - Who is asking is a pass: a key made by the airline's owner (public.admin_pass_create), sent as
//    "Authorization: Bearer door_…" or as the last part of the address (…/functions/v1/door/door_…) for a client that
//    has no place for a key. The database keeps only the key's hash, and checks the pass on every call.
//  - What can be asked is the game's list (table consultant_lookups, migration 0074): every row is an MCP tool, the
//    ready questions (consultant_prompts) are MCP prompts and the playbook's topics are MCP resources. A row added to
//    the list is offered here without a change to this function.
//  - Every answer comes from public.door_call, which fences it to the pass's airline, counts it against the day's
//    limits and writes the log. This function holds no rule of its own: it only translates MCP to those two calls.
// Read only: nothing here can change the game. Deployed with verify_jwt OFF (the pass is the check).
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by the platform. No key or pass is ever logged or returned.
// Transport: MCP's streamable HTTP without sessions or streams: one JSON answer per POST.
import { createClient } from 'npm:@supabase/supabase-js@2';

const FN_VERSION = 1;
const VERSIONS = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];   // MCP protocol versions answered as asked
const MAX_RESULT_CHARS = 40_000;
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, content-type, accept, mcp-protocol-version, mcp-session-id, last-event-id',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const send = (status: number, body: unknown, more: Record<string, string> = {}) =>
  new Response(body === null ? null : JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', ...more } });

type Field = { name: string; type: string; optional?: boolean; note?: string };
type Lookup = { name: string; kind: string; slow?: boolean; does: string; fields: Field[]; max_chars?: number };
type Prompt = { key: string; title: string; ask: string; read_first: string[] };
type Open = { airline_code: string; brief: string; lookups: Lookup[]; prompts: Prompt[]; topics: { topic: number; title: string }[] };
type Rpc = { jsonrpc?: string; id?: string | number | null; method?: string; params?: Record<string, unknown> };
class Closed extends Error {}

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  { auth: { persistSession: false, autoRefreshToken: false } });

const KEY = /^door_[0-9a-f]{64}$/;
function keyOf(req: Request) {
  const bearer = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (KEY.test(bearer)) return bearer;
  const last = new URL(req.url).pathname.split('/').filter(Boolean).pop() ?? '';
  return KEY.test(last) ? last : '';
}

// A row's fields as the JSON schema of its tool (as the consultant function builds them for the in-game consultant).
const schema = (l: Lookup) => ({
  type: 'object',
  properties: Object.fromEntries((l.fields ?? []).map((f) => [f.name,
    f.type === 'int' ? { type: 'integer', description: f.note }
    : f.type === 'ints' ? { type: 'array', items: { type: 'integer' }, description: f.note }
    : f.type === 'json' ? { description: f.note }
    : { type: 'string', description: f.note }])),
  required: (l.fields ?? []).filter((f) => !f.optional).map((f) => f.name),
});

async function ask(key: string, name: string, args: unknown, most = MAX_RESULT_CHARS) {
  const r = await db.rpc('door_call', { p_key: key, p_name: name, p_args: args ?? {} });
  if (r.error && /door is closed/i.test(r.error.message ?? '')) throw new Closed();
  const d = r.data as unknown;
  const failed = !!r.error || (!!d && typeof d === 'object' && !Array.isArray(d) && 'error' in (d as object) && Object.keys(d as object).length === 1);
  let text = r.error ? JSON.stringify({ error: 'That look-up failed' }) : JSON.stringify(d);
  if (text.length > most) text = text.slice(0, most) + ' …(cut: too long)';
  return { text, failed, data: d };
}

// One MCP message in, its answer out (null for a notification, which gets none).
async function answer(m: Rpc, key: string): Promise<unknown | null> {
  const ok = (result: unknown) => ({ jsonrpc: '2.0', id: m.id, result });
  const no = (code: number, message: string) => ({ jsonrpc: '2.0', id: m?.id ?? null, error: { code, message } });
  if (!m || typeof m.method !== 'string') return no(-32600, 'Not a request');
  if (m.id === undefined || m.id === null) return null;
  if (m.method === 'ping') return ok({});
  const opened = await db.rpc('door_open', { p_key: key });
  if (opened.error) throw new Closed();
  const o = opened.data as Open, p = m.params ?? {};
  switch (m.method) {
    case 'initialize': {
      const want = String(p.protocolVersion ?? '');
      return ok({
        protocolVersion: VERSIONS.includes(want) ? want : VERSIONS[1],
        capabilities: { tools: {}, prompts: {}, resources: {} },
        serverInfo: { name: 'airline-game-door', title: `Airline ${o.airline_code}: the consultant's door`, version: String(FN_VERSION) },
        instructions: o.brief,
      });
    }
    case 'tools/list':
      return ok({ tools: o.lookups.map((l) => ({ name: l.name, description: l.does, inputSchema: schema(l),
                                                 annotations: { readOnlyHint: true, openWorldHint: false } })) });
    case 'tools/call': {
      const name = String(p.name ?? ''), row = o.lookups.find((l) => l.name === name);
      if (!row) return no(-32602, `Unknown tool: ${name.slice(0, 60)}`);
      const a = await ask(key, name, p.arguments, Math.min(MAX_RESULT_CHARS, row.max_chars ?? MAX_RESULT_CHARS));
      return ok({ content: [{ type: 'text', text: a.text }], isError: a.failed });
    }
    case 'prompts/list':
      return ok({ prompts: o.prompts.map((q) => ({ name: q.key, title: q.title, description: q.ask })) });
    case 'prompts/get': {
      const q = o.prompts.find((x) => x.key === String(p.name ?? ''));
      if (!q) return no(-32602, 'Unknown prompt');
      return ok({ description: q.title, messages: [{ role: 'user', content: { type: 'text', text: `${q.ask} Read first: ${q.read_first.join(', ')}.` } }] });
    }
    case 'resources/list':
      return ok({ resources: o.topics.map((t) => ({ uri: `door://context/${t.topic}`, name: `context-${t.topic}`, title: t.title, mimeType: 'text/plain' })) });
    case 'resources/templates/list':
      return ok({ resourceTemplates: [] });
    case 'resources/read': {
      const hit = /^door:\/\/context\/(\d+)$/.exec(String(p.uri ?? ''));
      if (!hit || !o.topics.some((t) => String(t.topic) === hit[1])) return no(-32002, 'Unknown resource');
      const a = await ask(key, 'context', { topic: hit[1] });
      const text = a.failed ? a.text : String((a.data as { text?: string })?.text ?? '');
      return ok({ contents: [{ uri: String(p.uri), mimeType: 'text/plain', text }] });
    }
    default:
      return no(-32601, `Method not found: ${m.method.slice(0, 60)}`);
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return send(405, { error: 'Use POST' }, { Allow: 'POST, OPTIONS' });   // no stream is offered
  const key = keyOf(req);
  const shut = () => send(401, { jsonrpc: '2.0', id: null, error: { code: -32001, message: 'This door is closed: ask the airline\'s owner for a new address' } },
                          { 'WWW-Authenticate': 'Bearer' });
  if (!key) return shut();
  let body: unknown;
  try { body = await req.json(); } catch { return send(400, { jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Not JSON' } }); }
  try {
    if (Array.isArray(body)) {
      const out = (await Promise.all(body.slice(0, 20).map((m) => answer(m as Rpc, key)))).filter((x) => x !== null);
      return out.length ? send(200, out) : send(202, null);
    }
    const one = await answer(body as Rpc, key);
    return one === null ? send(202, null) : send(200, one);
  } catch (e) {
    if (e instanceof Closed) return shut();
    return send(500, { jsonrpc: '2.0', id: (body as Rpc)?.id ?? null, error: { code: -32603, message: 'The door failed to answer' } });
  }
});
