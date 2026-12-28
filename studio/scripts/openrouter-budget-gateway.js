import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { BUILD_BUDGETS } from '../lib/build-governance.js';
import { calculateRequestReservation, createRunLedger, extractGenerationId, extractSettledCost, ledgerPublicView, reconcileLedger } from '../lib/build-meter.js';

const PORT = Number(process.env.BUILD_GATEWAY_PORT || 8766);
const API = 'https://openrouter.ai/api/v1';
const KEY = process.env.OPENROUTER_API_KEY;
const GH_TOKEN = process.env.GH_TOKEN;
const REPOSITORY = process.env.GH_REPOSITORY;
const ISSUE = Number(process.env.CARD_NUMBER);
const MODEL = String(process.env.MODEL || '').replace(/^openrouter\//, '');
if (!KEY || !GH_TOKEN || !REPOSITORY || !Number.isSafeInteger(ISSUE) || ISSUE < 1 || !MODEL) throw new Error('Build gateway credentials and task identity are required.');

const ledger = createRunLedger({ issueNumber: ISSUE, model: MODEL });
const marker = '<!-- studio-build-cost-ledger:v1 -->';
let commentId = null;
let pricingCache = new Map();
let fatal = null;
let queue = Promise.resolve();

async function github(path, options = {}) {
  const response = await fetch('https://api.github.com/repos/' + REPOSITORY + path, {
    ...options,
    headers: { Authorization: 'Bearer ' + GH_TOKEN, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'Content-Type': 'application/json', ...(options.headers || {}) }
  });
  if (!response.ok) throw new Error('GitHub ledger persistence failed (' + response.status + ').');
  return response.status === 204 ? null : response.json();
}
function commentBody() {
  const data = ledgerPublicView(ledger);
  return marker + '\n**Studio model cost ledger**\n\n'
    + '- Status: `' + data.status + '`\n'
    + '- Model: `' + data.model + '`\n'
    + '- Child: `' + data.child_id + '` · cap $' + data.child_cap_usd.toFixed(2) + '\n'
    + '- Master cap: $' + data.master_cap_usd.toFixed(2) + '\n'
    + '- Actual settled: $' + data.spent_usd.toFixed(6) + '\n'
    + '- Reserved / unsettled: $' + data.reserved_usd.toFixed(6) + '\n'
    + '- Remaining child / master: $' + data.remaining_child_usd.toFixed(6) + ' / $' + data.remaining_master_usd.toFixed(6) + '\n\n'
    + '```json\n' + JSON.stringify(data, null, 2) + '\n```';
}
async function persistLedger() {
  const body = commentBody();
  try {
  if (commentId) {
    await github('/issues/comments/' + commentId, { method: 'PATCH', body: JSON.stringify({ body }) });
  } else {
    const comments = await github('/issues/' + ISSUE + '/comments?per_page=100');
    const existing = comments.find(item => item.body?.includes(marker));
    if (existing) {
      commentId = existing.id;
      await github('/issues/comments/' + commentId, { method: 'PATCH', body: JSON.stringify({ body }) });
    } else {
      const created = await github('/issues/' + ISSUE + '/comments', { method: 'POST', body: JSON.stringify({ body }) });
      commentId = created.id;
    }
  }
  } catch (error) { fatal = new Error('Persistent cost ledger unavailable; fail-closed: ' + String(error?.message || error)); throw fatal; }
}
async function pricingFor(model) {
  const cached = pricingCache.get(model);
  if (cached && Date.now() - cached.at < 300_000) return cached.value;
  const response = await fetch(API + '/models', { headers: { Authorization: 'Bearer ' + KEY } });
  if (!response.ok) throw new Error('Could not retrieve current OpenRouter model pricing (' + response.status + ').');
  const payload = await response.json();
  const found = payload.data?.find(item => item.id === model);
  if (!found?.pricing) throw new Error('OpenRouter returned no pricing record for ' + model + '.');
  const value = {
    prompt: found.pricing.prompt,
    completion: found.pricing.completion,
    input_cache_write: found.pricing.input_cache_write,
    internal_reasoning: found.pricing.internal_reasoning
  };
  pricingCache.set(model, { at: Date.now(), value });
  return value;
}
async function generationCost(id) {
  if (!id) return null;
  for (let attempt = 0; attempt < 3; attempt++) {
    if (attempt) await new Promise(resolve => setTimeout(resolve, 1000));
    try {
      const response = await fetch(API + '/generation?id=' + encodeURIComponent(id), { headers: { Authorization: 'Bearer ' + KEY } });
      if (!response.ok) continue;
      const data = await response.json();
      const cost = extractSettledCost(data);
      if (cost !== null) return cost;
    } catch {}
  }
  return null;
}
async function serial(run) {
  const next = queue.then(run, run);
  queue = next.catch(() => {});
  return next;
}
function json(res, status, value) {
  res.writeHead(status, { 'content-type': 'application/json', 'cache-control': 'no-store' });
  res.end(JSON.stringify(value));
}
function rejectUnsupported(body) {
  const content = body.messages?.flatMap(message => Array.isArray(message.content) ? message.content : []) || [];
  if (content.some(part => part?.type !== 'text')) throw new Error('Image/audio/video content is not supported by the metered text gateway.');
  if (body.stream !== undefined && typeof body.stream !== 'boolean') throw new Error('Invalid stream flag.');
  if (body.model !== MODEL) throw new Error('This build is authorised for model ' + MODEL + ' only; requested model ' + body.model + '.');
  if (body.provider?.allow_fallbacks === true || body.provider?.sort || body.provider?.order?.length) throw new Error('Provider fallback/routing overrides are disabled for budget enforcement.');
}
async function settleRequest(requestId, actual, generationId) {
  reconcileLedger(ledger, requestId, actual, generationId);
  if (actual === null) fatal = new Error('OpenRouter actual usage is unknown; the reserved amount remains locked and further model requests are blocked.');
  await persistLedger();
  if (ledger.status === 'over_budget') fatal = new Error('The provider charge exceeded the reserved amount and crossed a budget cap. Further requests are blocked.');
}
async function handleCompletion(req, res, rawBody) {
  const body = JSON.parse(rawBody);
  rejectUnsupported(body);
  if (fatal || ledger.status !== 'running') throw fatal || new Error('Build budget is no longer available.');
  const pricing = await pricingFor(body.model);
  const reservation = calculateRequestReservation({
    body, pricing, spent: ledger.spent_usd, reserved: ledger.reserved_usd,
    childCap: BUILD_BUDGETS.child_hard_cap, masterCap: BUILD_BUDGETS.master_hard_cap
  });
  const requestId = randomUUID();
  const record = {
    request_id: requestId, model: body.model, generation_id: null,
    reserved_usd: reservation.reservation, actual_usd: null, status: 'reserved',
    prompt_tokens: null, completion_tokens: null, started_at: new Date().toISOString()
  };
  ledger.requests.push(record);
  ledger.reserved_usd = Math.round((ledger.reserved_usd + reservation.reservation) * 1e6) / 1e6;
  await persistLedger(); // Reservation must be durable before forwarding any billable request.
  if (reservation.warning) console.warn('Build budget warning: request reservation has crossed 70%.');

  let upstream;
  try {
    upstream = await fetch(API + '/chat/completions', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + KEY, 'Content-Type': 'application/json', Accept: body.stream ? 'text/event-stream' : 'application/json' },
      body: JSON.stringify(reservation.forwardedBody)
    });
  } catch (error) {
    fatal = new Error('Upstream outcome is unknown; reservation retained and further requests blocked: ' + String(error?.message || error));
    const record = ledger.requests.find(item => item.request_id === requestId);
    if (record) record.status = 'upstream_outcome_unknown';
    ledger.status = 'blocked_usage_unknown';
    await persistLedger();
    throw fatal;
  }
  if (!upstream.ok) {
    const text = await upstream.text();
    let parsed; try { parsed = JSON.parse(text); } catch {}
    const generationId = extractGenerationId(parsed);
    const actual = extractSettledCost(parsed) ?? await generationCost(generationId);
    await settleRequest(requestId, actual, generationId);
    if (!res.headersSent) json(res, upstream.status, parsed || { error: { message: 'OpenRouter request failed.' } });
    return;
  }
  if (!body.stream) {
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch { payload = null; }
    const generationId = extractGenerationId(payload);
    const actual = extractSettledCost(payload) ?? await generationCost(generationId);
    record.prompt_tokens = payload?.usage?.prompt_tokens ?? null;
    record.completion_tokens = payload?.usage?.completion_tokens ?? null;
    await settleRequest(requestId, actual, generationId);
    res.writeHead(upstream.status, { 'content-type': upstream.headers.get('content-type') || 'application/json', 'cache-control': 'no-store' });
    res.end(text);
    return;
  }

  res.writeHead(upstream.status, { 'content-type': upstream.headers.get('content-type') || 'text/event-stream', 'cache-control': 'no-cache, no-transform', connection: 'keep-alive' });
  const reader = upstream.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '', generationId = null, actual = null, promptTokens = null, completionTokens = null;
  const consume = chunk => {
    buffer += chunk;
    const events = buffer.split('\n\n');
    buffer = events.pop() || '';
    for (const event of events) {
      for (const line of event.split('\n')) {
        if (!line.startsWith('data:')) continue;
        const value = line.slice(5).trim();
        if (!value || value === '[DONE]') continue;
        try {
          const payload = JSON.parse(value);
          generationId = extractGenerationId(payload) || generationId;
          actual = extractSettledCost(payload) ?? actual;
          promptTokens = payload.usage?.prompt_tokens ?? promptTokens;
          completionTokens = payload.usage?.completion_tokens ?? completionTokens;
        } catch {}
      }
    }
  };
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      const chunk = decoder.decode(value, { stream: true });
      consume(chunk);
      if (!res.destroyed) res.write(Buffer.from(chunk));
    }
    const tail = decoder.decode();
    if (tail) { consume(tail); if (!res.destroyed) res.write(tail); }
    if (buffer.trim()) { const finalEvent = buffer; buffer = ''; consume(finalEvent + '\\n\\n'); }
  } finally {
    if (!res.destroyed) res.end();
  }
  actual = actual ?? await generationCost(generationId);
  record.prompt_tokens = promptTokens;
  record.completion_tokens = completionTokens;
  await settleRequest(requestId, actual, generationId);
}

const server = createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') return json(res, fatal ? 503 : 200, { ok: !fatal, status: ledger.status });
  if (req.method === 'POST' && req.url === '/admin/finalize') {
    try {
      let raw = ''; for await (const chunk of req) raw += chunk;
      const outcome = JSON.parse(raw || '{}').outcome;
      if (ledger.status === 'running') ledger.status = outcome === 'success' ? 'completed' : 'failed';
      await persistLedger();
      return json(res, 200, ledgerPublicView(ledger));
    } catch (error) { return json(res, 500, { error: { message: String(error?.message || error) } }); }
  }
  if (req.method === 'GET' && req.url.startsWith('/api/v1/models')) {
    try {
      const upstream = await fetch(API + req.url, { headers: { Authorization: 'Bearer ' + KEY } });
      const payload = await upstream.text();
      res.writeHead(upstream.status, { 'content-type': upstream.headers.get('content-type') || 'application/json', 'cache-control': 'no-store' });
      return res.end(payload);
    } catch { return json(res, 502, { error: { message: 'OpenRouter model catalogue unavailable.' } }); }
  }
  if (req.method !== 'POST' || req.url !== '/api/v1/chat/completions') return json(res, 404, { error: { message: 'Not found.' } });
  if (fatal) return json(res, 402, { error: { message: 'Build budget gateway is fail-closed: ' + fatal.message } });
  try {
    const chunks = [];
    let size = 0;
    for await (const chunk of req) {
      size += chunk.length;
      if (size > 20 * 1024 * 1024) throw new Error('Request body exceeds 20 MB.');
      chunks.push(chunk);
    }
    const rawBody = Buffer.concat(chunks).toString('utf8');
    await serial(() => handleCompletion(req, res, rawBody));
  } catch (error) {
    console.error('Budget gateway blocked request:', String(error?.message || error));
    if (!res.headersSent) json(res, 402, { error: { message: String(error?.message || 'Budget gateway rejected the request.') } });
    else if (!res.destroyed) res.end();
  }
});

await persistLedger();
server.listen(PORT, '127.0.0.1', () => console.log('OpenRouter budget gateway listening on 127.0.0.1:' + PORT));
