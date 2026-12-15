// Stand-in for the Claude Messages API, so the consultant edge function can be tested end to end without a key or the
// internet. Turn 1 asks for the overview, routes and fleet; turn 2 runs two quotes and one the door must refuse (when the
// list offers quotes: migration 0074); the last turn hands in a report that uses the first route and
// aircraft it was shown (the route by its airport codes, as a model may, to test that the function turns it into the id;
// and one action with a made-up aircraft, to test that it is dropped). Every request is appended to /tmp/claude_stub.log (one JSON per line) for e2e.py to check.
// Migration 0079: the same server stands in for OpenRouter. GET /api/v1/models and /api/v1/benchmarks give a small
// world of models (six free and one paid within a few points, plus some the band's rule must leave out); POST
// /api/v1/chat/completions answers in OpenAI's format: the model 'stub/busy:free' always answers 429 (the band must
// fall back), the others read the brief and the routes, then hand in a report. Logged with api 'openrouter'.
// Usage: node claude_stub.mjs   (port 54331, or PORT)
import http from 'http';
import fs from 'fs';

const PORT = Number(process.env.PORT || 54331);
const LOG = process.env.CLAUDE_STUB_LOG || '/tmp/claude_stub.log';
const ID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/;

// OpenRouter's lists as the band's rule reads them (prices per token as text; Artificial Analysis scores)
const OR_MODELS = [
  ['stub/busy:free', 'Stub: Busy (free)', 0, 0, 48], ['stub/fine:free', 'Stub: Fine (free)', 0, 0, 47],
  ['stub/third:free', 'Stub: Third (free)', 0, 0, 46], ['stub/fourth:free', 'Stub: Fourth (free)', 0, 0, 45],
  ['stub/paid', 'Stub: Paid', 0.0000002, 0.0000004, 44], ['stub/far:free', 'Stub: Far (free)', 0, 0, 20],
  ['stub/dear', 'Stub: Dear', 0.00001, 0.00003, 60],
].map(([id, name, pin, pout, sc]) => ({ id, name, pricing: { prompt: String(pin), completion: String(pout) }, context_length: 131072,
  supported_parameters: ['tools', 'tool_choice', 'max_tokens'], _score: sc }));

function openrouter(req, res, raw) {
  const send = (status, j) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(j)); };
  const key = Boolean((req.headers.authorization ?? '').startsWith('Bearer '));
  if (req.method === 'GET') {
    fs.appendFileSync(LOG, JSON.stringify({ api: 'openrouter', headers: { key }, get: req.url }) + '\n');
    if (req.url.startsWith('/api/v1/models')) return send(200, { data: OR_MODELS.map(({ _score, ...m }) => m) });
    if (req.url.startsWith('/api/v1/benchmarks')) return send(200, { data: OR_MODELS.map((m) => ({ source: 'artificial-analysis',
      model_permaslug: m.id.split(':')[0], display_name: m.name.replace(/^[^:]+:\s*/, '').replace(/\s*\(free\)$/, ''),
      intelligence_index: m._score, agentic_index: null, coding_index: null })), meta: { as_of: new Date().toISOString() } });
    return send(404, { error: { message: 'Not found' } });
  }
  const body = JSON.parse(raw || '{}');
  fs.appendFileSync(LOG, JSON.stringify({ api: 'openrouter', headers: { key }, body }) + '\n');
  if (body.model === 'stub/busy:free') return send(429, { error: { code: 429, message: 'Rate limit exceeded: free-models-per-day' } });
  const msgs = body.messages ?? [];
  const turn = msgs.filter((m) => m.role === 'assistant').length;
  const forced = body.tool_choice && body.tool_choice !== 'auto';
  const usage = { prompt_tokens: 3000 + 900 * turn, completion_tokens: 250, prompt_tokens_details: { cached_tokens: 0 },
                  cost: body.model === 'stub/paid' ? 0.0004 : 0 };
  let calls;
  if (turn === 0 && !forced) calls = [['c_0', 'brief', {}], ['c_1', 'routes', {}]];
  else {
    const routes = JSON.parse(msgs.find((m) => m.role === 'tool' && m.tool_call_id === 'c_1')?.content ?? '[]');
    calls = [['c_9', 'submit_report', {
      summary: `Budget stub report by ${body.model}: one thin route.`,
      problems: [{ title: 'Seats flying empty', evidence: `Route ${routes[0]?.from}-${routes[0]?.to}.`, tag: 'Likely' }],
      actions: [{ title: 'Hedge a quarter of fuel', fn: 'set_hedge', share: 0.25, why: 'Shocks.', effect: 'Rs 0 to 1 lakh a week', risk: 'Fuel may fall.', tag: 'Guessing' }],
    }]];
  }
  send(200, { id: `gen-stub-${turn}`, model: body.model, provider: 'StubHost', choices: [{ index: 0, finish_reason: 'tool_calls', message: {
    role: 'assistant', content: turn === 0 ? 'Reading the brief.' : null,
    tool_calls: calls.map(([id, name, input]) => ({ id, type: 'function', function: { name, arguments: JSON.stringify(input) } })) } }], usage });
}

http.createServer((req, res) => {
  let raw = '';
  req.on('data', (c) => (raw += c));
  req.on('end', () => {
    if (req.url.startsWith('/api/v1/')) return openrouter(req, res, raw);
    const body = JSON.parse(raw || '{}');
    fs.appendFileSync(LOG, JSON.stringify({ api: 'anthropic', headers: { key: Boolean(req.headers['x-api-key']), version: req.headers['anthropic-version'] }, body }) + '\n');
    const turn = (body.messages ?? []).filter((m) => m.role === 'assistant').length;
    const usage = { input_tokens: 400, cache_creation_input_tokens: turn ? 900 : 2600, cache_read_input_tokens: turn ? 2600 : 0, output_tokens: 300 };
    let content;
    const offered = (body.tools ?? []).map((t) => t.name);
    if (turn === 0 && body.tool_choice?.type !== 'tool') {
      content = [{ type: 'text', text: 'Looking at the books.' },
        ...['overview', 'routes', 'fleet'].map((name, i) => ({ type: 'tool_use', id: `toolu_${i}`, name, input: {} }))];
    } else if (turn === 1 && body.tool_choice?.type !== 'tool' && offered.includes('connection_quote')) {
      // migration 0074: the list offers the quotes. Run the card's quote on the first route, ask what closing it would cost,
      // and try a route that is not this airline's (the door must refuse it)
      const seen = body.messages.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((b) => b.type === 'tool_result');
      const first = JSON.parse(seen.find((r) => r.tool_use_id === 'toolu_1')?.content ?? '[]')[0]?.route_id;
      content = [{ type: 'tool_use', id: 'toolu_5', name: 'connection_quote', input: { route_id: first } },
                 { type: 'tool_use', id: 'toolu_6', name: 'price_quote', input: { kind: 'close_route', route_id: first } },
                 { type: 'tool_use', id: 'toolu_7', name: 'connection_quote', input: { route_id: '00000000-0000-0000-0000-000000000000' } }];
    } else {
      const results = body.messages.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((b) => b.type === 'tool_result');
      const routes = JSON.parse(results.find((r) => r.tool_use_id === 'toolu_1')?.content ?? '[]');
      const fleet = JSON.parse(results.find((r) => r.tool_use_id === 'toolu_2')?.content ?? '[]');
      const route = routes[0]?.route_id, aircraft = fleet.find((a) => a.status === 'active')?.aircraft_id;
      content = [{ type: 'tool_use', id: 'toolu_9', name: 'submit_report', input: {
        summary: 'Stub report: the airline flies one thin route and pays for more seats than it fills.',
        problems: [
          { title: 'Seats flying empty', evidence: `Route ${routes[0]?.from}-${routes[0]?.to}: load ${routes[0]?.load_factor_28d}.`, tag: 'Certain' },
          { title: 'Fuel unhedged', evidence: 'No fuel hedge while fuel is above normal.', tag: 'Likely' },
          { title: 'Thin network', evidence: 'One route carries the whole fleet.', tag: 'Guessing' },
        ],
        actions: [
          { title: 'Sell connections over this route', fn: 'set_network', route_id: `${routes[0]?.from}\u2013${routes[0]?.to}`, on: true, conn_share: 0.5, why: 'Empty seats earn nothing.', effect: 'Rs 1 to 3 lakh a week', risk: 'Local travellers turned away on full flights.', tag: 'Likely' },
          { title: 'Hedge a quarter of fuel', fn: 'set_hedge', share: 0.25, why: 'Shocks cost more than the 2%.', effect: 'Rs 0 to 1 lakh a week', risk: 'Fuel may fall.', tag: 'Guessing' },
          { title: 'A made-up aircraft', fn: 'return_aircraft', aircraft_id: '00000000-0000-0000-0000-000000000000', why: 'x', effect: 'x', risk: 'x', tag: 'Certain' },
        ],
        missing: ID.test(String(aircraft)) ? null : 'No active aircraft was shown',
      } }];
    }
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ id: 'msg_stub', type: 'message', role: 'assistant', model: body.model, content,
      stop_reason: 'tool_use', usage }));
  });
}).listen(PORT, () => console.log(`claude stub on http://localhost:${PORT}`));
