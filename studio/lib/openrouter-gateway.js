import { randomUUID } from 'node:crypto';
import { calculateRequestReservation, extractGenerationId, extractSettledCost, isDefinitiveProviderRejection, requestFingerprint } from './build-meter.js';
import { isTemporaryBuildTrial } from './build-governance.js';
import { getBuildSessionByToken, reserveBuildSpend, settleBuildSpend } from './build-ledger-store.js';

const API = 'https://openrouter.ai/api/v1';
const pricingCache = new Map();

async function readBody(req, limit = 20 * 1024 * 1024) {
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > limit) throw new Error('Request body exceeds 20 MB.');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}
function sendJson(res, status, payload) {
  if (res.headersSent || res.destroyed) return;
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json');
  res.setHeader('Cache-Control', 'private, no-store');
  res.end(JSON.stringify(payload));
}
function bearer(req) {
  return /^Bearer ([a-f0-9]{64})$/i.exec(String(req.headers.authorization || ''))?.[1] || '';
}
function rejectUnsupported(body, session) {
  const content = body.messages?.flatMap(message => Array.isArray(message.content) ? message.content : []) || [];
  if (content.some(part => part?.type !== 'text')) throw new Error('Image/audio/video content is not supported by the metered text gateway.');
  if (!Array.isArray(body.messages) || !body.messages.length) throw new Error('Only chat-completion requests with messages are supported.');
  if (body.model !== session.model) throw new Error('This build session is authorised for model ' + session.model + ' only.');
  if (body.models || body.route || body.plugins?.length) throw new Error('Fallback model lists, routing overrides and billable plugins are disabled.');
  if (body.provider?.allow_fallbacks === true) throw new Error('Provider fallbacks are disabled by the build budget gateway.');
  if (body.provider && Object.keys(body.provider).some(key => key !== 'allow_fallbacks')) throw new Error('Provider selection overrides are not allowed.');
  if (body.modalities?.some?.(m => m !== 'text')) throw new Error('Only text model requests are supported.');
}
async function pricingFor(model, key) {
  const cached = pricingCache.get(model);
  if (cached && cached.expires_at > Date.now()) return cached.pricing;
  if (!key) throw new Error('This build session has no provider-limited OpenRouter key.');
  const response = await fetch(API + '/models', { headers: { Authorization: 'Bearer ' + key }, signal: AbortSignal.timeout(15_000) });
  if (!response.ok) throw new Error('Could not retrieve current OpenRouter model pricing (' + response.status + ').');
  const payload = await response.json();
  const found = payload.data?.find(item => item.id === model);
  if (!found?.pricing) throw new Error('No published OpenRouter pricing was found for ' + model + '. Request blocked.');
  const pricing = {
    prompt: found.pricing.prompt, completion: found.pricing.completion,
    input_cache_write: found.pricing.input_cache_write,
    internal_reasoning: found.pricing.internal_reasoning,
    request: found.pricing.request
  };
  pricingCache.set(model, { pricing, expires_at: Date.now() + 5 * 60_000 });
  return pricing;
}
async function generationCost(id, key) {
  if (!id || !key) return null;
  for (let attempt = 0; attempt < 3; attempt++) {
    if (attempt) await new Promise(resolve => setTimeout(resolve, 1000));
    try {
      const response = await fetch(API + '/generation?id=' + encodeURIComponent(id), { headers: { Authorization: 'Bearer ' + key }, signal: AbortSignal.timeout(10_000) });
      if (!response.ok) continue;
      const payload = await response.json();
      const cost = extractSettledCost(payload);
      if (cost !== null) return cost;
    } catch {}
  }
  return null;
}
async function settle(requestId, actual, generationId, promptTokens, completionTokens, providerRejection = null) {
  await settleBuildSpend({
    request_id: requestId, actual_usd: actual, generation_id: generationId,
    prompt_tokens: promptTokens, completion_tokens: completionTokens, provider_rejection: providerRejection
  });
}
async function proxyModels(req, res, key) {
  // The Vercel rewrite adds "path" to identify the gateway endpoint. It is
  // internal routing metadata, not an OpenRouter models API query parameter.
  const requestUrl = new URL(req.url || '/', 'http://localhost');
  requestUrl.searchParams.delete('path');
  const query = requestUrl.searchParams.toString();
  const response = await fetch(API + '/models' + (query ? '?' + query : ''), {
    headers: { Authorization: 'Bearer ' + key }, signal: AbortSignal.timeout(20_000)
  });
  const body = await response.arrayBuffer();
  res.statusCode = response.status;
  res.setHeader('Content-Type', response.headers.get('content-type') || 'application/json');
  res.setHeader('Cache-Control', 'private, no-store');
  res.end(Buffer.from(body));
}
async function proxyCompletion(req, res, session, body) {
  rejectUnsupported(body, session);
  const key = session.provider_api_key;
  const trialMode = isTemporaryBuildTrial(session.issue_number);
  const pricing = trialMode ? null : await pricingFor(body.model, key);
  const reservation = calculateRequestReservation({
    body, pricing, trialMode,
    childSpent: Number(session.spent_usd || 0),
    childReserved: Number(session.reserved_usd || 0),
    masterSpent: Number(session.master_spent_usd || 0),
    masterReserved: Number(session.master_reserved_usd || 0),
    childCap: Number(session.child_cap_usd),
    masterCap: Number(session.master_cap_usd)
  });
  const requestId = randomUUID();
  console.info('Build model request limits', JSON.stringify({ issue_number: session.issue_number, model: body.model, requested_output_tokens: reservation.requested_output_tokens, forwarded_output_tokens: reservation.output_token_limit, trial_mode: trialMode }));
  if (trialMode) console.warn('Temporary Issue #174 budget trial: predictive reservation and the 85% pre-request threshold are paused; the OpenRouter child key remains capped at $0.25.');
  else if (reservation.warning) console.warn('Build budget warning: this request takes usage above 70% of the child or master allowance.');
  await reserveBuildSpend({
    issue_number: Number(session.issue_number), child_key: session.child_key,
    session_id: session.session_id, request_id: requestId, request_hash: requestFingerprint(body),
    reserved_usd: reservation.reservation, model: body.model,
    workflow_run_id: session.workflow_run_id, run_attempt: session.run_attempt
  });

  let upstream;
  try {
    upstream = await fetch(API + '/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + key, 'Content-Type': 'application/json',
        Accept: body.stream ? 'text/event-stream' : 'application/json'
      },
      body: JSON.stringify(reservation.forwardedBody),
      signal: AbortSignal.timeout(250_000)
    });
  } catch (error) {
    await settle(requestId, null, null, null, null);
    throw new Error('OpenRouter request outcome is unknown. Its reservation remains locked and this build is blocked: ' + String(error?.message || error));
  }

  if (!upstream.ok) {
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch {}
    const generationId = extractGenerationId(payload);
    const actual = extractSettledCost(payload) ?? await generationCost(generationId, key);
    if (actual === null && isDefinitiveProviderRejection({ status: upstream.status, payload })) {
      const rejection = { status: upstream.status, message: String(payload?.error?.message || payload?.message || 'Provider rejected request before generation.').slice(0, 500) };
      await settle(requestId, 0, null, null, null, rejection);
      console.warn('OpenRouter definitively rejected the request before generation; zero-cost rejection recorded and reservation released.', JSON.stringify({ issue_number: session.issue_number, status: upstream.status }));
    } else {
      await settle(requestId, actual, generationId, payload?.usage?.prompt_tokens, payload?.usage?.completion_tokens);
    }
    res.statusCode = upstream.status;
    res.setHeader('Content-Type', upstream.headers.get('content-type') || 'application/json');
    res.end(text);
    return;
  }

  if (!body.stream) {
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch { payload = null; }
    const generationId = extractGenerationId(payload);
    const actual = extractSettledCost(payload) ?? await generationCost(generationId, key);
    await settle(requestId, actual, generationId, payload?.usage?.prompt_tokens, payload?.usage?.completion_tokens);
    res.statusCode = upstream.status;
    res.setHeader('Content-Type', upstream.headers.get('content-type') || 'application/json');
    res.setHeader('Cache-Control', 'private, no-store');
    res.end(text);
    return;
  }

  res.statusCode = upstream.status;
  res.setHeader('Content-Type', upstream.headers.get('content-type') || 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache, no-transform');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders?.();
  const reader = upstream.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '', generationId = null, actual = null, promptTokens = null, completionTokens = null;
  const consume = chunk => {
    buffer += chunk.replace(/\r\n/g, '\n');
    const events = buffer.split('\n\n');
    buffer = events.pop() || '';
    for (const event of events) for (const line of event.split('\n')) {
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
    if (buffer.trim()) {
      const last = buffer;
      buffer = '';
      consume(last + '\n\n');
    }
  } catch (error) {
    await settle(requestId, null, generationId, promptTokens, completionTokens);
    if (!res.destroyed) res.end();
    throw error;
  }
  actual = actual ?? await generationCost(generationId, key);
  await settle(requestId, actual, generationId, promptTokens, completionTokens);
  if (!res.destroyed) res.end();
}

export async function handleOpenRouterGateway(req, res, route) {
  res.setHeader('Cache-Control', 'private, no-store');
  try {
        const token = bearer(req);
    if (!token) return sendJson(res, 401, { error: { message: 'A valid build-scoped gateway token is required.' } });
    const session = await getBuildSessionByToken(token);
    if (!session) return sendJson(res, 401, { error: { message: 'Build gateway session is expired or revoked.' } });
    if (route === 'models' && req.method === 'GET') return await proxyModels(req, res, session.provider_api_key);
    if (route !== 'chat/completions' || req.method !== 'POST') return sendJson(res, 404, { error: { message: 'Unsupported gateway route.' } });
    const raw = await readBody(req);
    let body;
    try { body = JSON.parse(raw); } catch { return sendJson(res, 400, { error: { message: 'Invalid JSON request body.' } }); }
    await proxyCompletion(req, res, session, body);
  } catch (error) {
    const message = String(error?.message || 'OpenRouter gateway failed.');
    const status = /duplicate/i.test(message) ? 409 : /budget|threshold|blocked|approval|over.?budget|in flight|unknown|reservation/i.test(message) ? 402 : 502;
    if (!res.headersSent) sendJson(res, status, { error: { message } });
    else if (!res.destroyed) res.end();
  }
}
