import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { BUILD_BUDGETS } from '../lib/build-governance.js';
import { calculateRequestReservation, extractGenerationId, extractSettledCost } from '../lib/build-meter.js';

const PORT = Number(process.env.BUILD_GATEWAY_PORT || 8766);
const API = 'https://openrouter.ai/api/v1';
const KEY = process.env.OPENROUTER_API_KEY;
const GH_TOKEN = process.env.GH_TOKEN;
const LEDGER_URL = process.env.STUDIO_BUILD_LEDGER_URL || 'https://airline-dev-studio.vercel.app/api/build-ledger';
const ISSUE = Number(process.env.CARD_NUMBER);
const MODEL = String(process.env.MODEL || '').replace(/^openrouter\//, '');
const CHILD_KEY = process.env.BUILD_CHILD_ID || 'execution';
const WORKFLOW_RUN_ID = Number(process.env.GITHUB_RUN_ID) || null;
const RUN_ATTEMPT = Number(process.env.GITHUB_RUN_ATTEMPT) || null;
if (!KEY || !GH_TOKEN || !Number.isSafeInteger(ISSUE) || ISSUE < 1 || !MODEL) throw new Error('Build gateway credentials and task identity are required.');

let ledger = null;
let fatal = null;
const pricingCache = new Map();
let queue = Promise.resolve();

async function ledgerAction(action, fields = {}) {
  const response = await fetch(LEDGER_URL, {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + GH_TOKEN, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ action, issue_number: ISSUE, child_key: CHILD_KEY, ...fields }),
    signal: AbortSignal.timeout(15_000)
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || data.ok !== true) throw new Error(data.error || 'Private Studio build ledger rejected the request (' + response.status + ').');
  ledger = data;
  return data;
}
async function pricingFor(model) {
  const cached = pricingCache.get(model);
  if (cached && Date.now() - cached.at < 300_000) return cached.value;
  const response = await fetch(API + '/models', { headers: { Authorization: 'Bearer ' + KEY }, signal: AbortSignal.timeout(15_000) });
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
      const response = await fetch(API + '/generation?id=' + encodeURIComponent(id), { headers: { Authorization: 'Bearer ' + KEY }, signal: AbortSignal.timeout(10_000) });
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
async function settleRequest(requestId, actual, generationId, promptTokens, completionTokens) {
  await ledgerAction('settle', {
    request_id: requestId, actual_usd: actual, generation_id: generationId,
    prompt_tokens: promptTokens, completion_tokens: completionTokens
  });
  if (actual === null) fatal = new Error('OpenRouter actual usage is unknown; the private ledger retains the reservation and blocks further model requests.');
  if (ledger.run?.status === 'over_budget' || ledger.task?.status === 'over_budget') fatal = new Error('The provider charge exceeded the budget. Further model requests are blocked.');
  if (ledger.run?.status === 'approval_required' || ledger.task?.status === 'approval_required') fatal = new Error('The 85% approval threshold has been reached. Further model requests require owner approval.');
}
async function handleCompletion(req, res, rawBody) {
  const body = JSON.parse(rawBody);
  rejectUnsupported(body);
  if (fatal || !ledger || ['blocked_usage_unknown','over_budget','approval_required'].includes(ledger.run?.status) || ['blocked_usage_unknown','over_budget','approval_required'].includes(ledger.task?.status)) {
    throw fatal || new Error('Build budget is blocked; no model request was sent.');
  }
  const pricing = await pricingFor(body.model);
  const reservation = calculateRequestReservation({
    body, pricing,
    childSpent: Number(ledger.task?.spent_usd || 0),
    childReserved: Number(ledger.task?.reserved_usd || 0),
    masterSpent: Number(ledger.run?.master_spent_usd || 0),
    masterReserved: Number(ledger.run?.master_reserved_usd || 0),
    childCap: Number(ledger.task?.child_cap_usd || BUILD_BUDGETS.child_hard_cap),
    masterCap: Number(ledger.run?.master_cap_usd || BUILD_BUDGETS.master_hard_cap)
  });
  const requestId = randomUUID();
  await ledgerAction('reserve', {
    request_id: requestId, reserved_usd: reservation.reservation, model: body.model,
    workflow_run_id: WORKFLOW_RUN_ID, run_attempt: RUN_ATTEMPT
  }); // Database row locks enforce the reservation across concurrent workflow runs.
  if (reservation.warning) console.warn('Build budget warning: reservation has crossed 70%.');

  let upstream;
  try {
    upstream = await fetch(API + '/chat/completions', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + KEY, 'Content-Type': 'application/json', Accept: body.stream ? 'text/event-stream' : 'application/json' },
      body: JSON.stringify(reservation.forwardedBody)
    });
  } catch (error) {
    fatal = new Error('Upstream outcome is unknown; the private ledger reservation is retained: ' + String(error?.message || error));
    await settleRequest(requestId, null, null, null, null);
    throw fatal;
  }
  if (!upstream.ok) {
    const text = await upstream.text();
    let parsed; try { parsed = JSON.parse(text); } catch {}
    const generationId = extractGenerationId(parsed);
    const actual = extractSettledCost(parsed) ?? await generationCost(generationId);
    await settleRequest(requestId, actual, generationId, parsed?.usage?.prompt_tokens, parsed?.usage?.completion_tokens);
    if (!res.headersSent) json(res, upstream.status, parsed || { error: { message: 'OpenRouter request failed.' } });
    return;
  }
  if (!body.stream) {
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch { payload = null; }
    const generationId = extractGenerationId(payload);
    const actual = extractSettledCost(payload) ?? await generationCost(generationId);
    await settleRequest(requestId, actual, generationId, payload?.usage?.prompt_tokens, payload?.usage?.completion_tokens);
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
    buffer = buffer.replace(/\r\n/g, '\n');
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
    if (buffer.trim()) { const finalEvent = buffer; buffer = ''; consume(finalEvent + '\n\n'); }
  } finally {
    if (!res.destroyed) res.end();
  }
  actual = actual ?? await generationCost(generationId);
  await settleRequest(requestId, actual, generationId, promptTokens, completionTokens);
}

const server = createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') return json(res, fatal ? 503 : 200, { ok: !fatal, status: ledger?.run?.status || 'starting', child_status: ledger?.task?.status || 'starting' });
  if (req.method === 'POST' && req.url === '/admin/finalize') {
    try {
      let raw = ''; for await (const chunk of req) raw += chunk;
      const outcome = JSON.parse(raw || '{}').outcome;
      const data = await ledgerAction('finalize', { outcome });
      return json(res, 200, data);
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

ledger = await ledgerAction('snapshot');
server.listen(PORT, '127.0.0.1', () => console.log('OpenRouter budget gateway listening on 127.0.0.1:' + PORT));
