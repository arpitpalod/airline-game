import { randomUUID } from 'node:crypto';
import { calculateRequestReservation, extractGenerationId, isDefinitiveProviderRejection, requestFingerprint } from './build-meter.js';
import { calculateModelCostInr, recordStudioModelHealth } from './provider-registry.js';
import { getBuildSessionByToken, reserveBuildSpend, settleBuildSpend } from './build-ledger-store.js';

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
  if (!Array.isArray(body.messages) || !body.messages.length) throw new Error('Only chat-completion requests with messages are supported.');
  const content = body.messages.flatMap(message => Array.isArray(message.content) ? message.content : []);
  if (content.some(part => part?.type !== 'text')) throw new Error('Image/audio/video content is not supported by the metered text gateway.');
  if (![session.model, session.provider_model_id].includes(body.model)) throw new Error('This build session is authorised for model ' + session.model + ' only.');
  if (body.models || body.route || body.plugins?.length) throw new Error('Fallback model lists, routing overrides and billable plugins are disabled.');
  if (body.provider?.allow_fallbacks === true) throw new Error('Provider fallbacks are disabled by the build budget gateway.');
  if (body.provider && Object.keys(body.provider).some(key => key !== 'allow_fallbacks')) throw new Error('Provider selection overrides are not allowed.');
  if (body.modalities?.some?.(m => m !== 'text')) throw new Error('Only text model requests are supported.');
}
function providerPricing(session) {
  const multiplier = session.rate_includes_gst ? 1 : 1 + Number(session.gst_rate || 0);
  const input = Number(session.input_inr_per_million);
  const cached = Number(session.cached_input_inr_per_million);
  const output = Number(session.output_inr_per_million);
  if (![input, cached, output].every(value => Number.isFinite(value) && value >= 0)) {
    throw new Error('No verified INR pricing is available for this provider/model. Request blocked.');
  }
  return {
    prompt: input * multiplier / 1_000_000,
    input_cache_write: cached * multiplier / 1_000_000,
    completion: output * multiplier / 1_000_000,
    internal_reasoning: output * multiplier / 1_000_000,
    request: 0
  };
}
function modelCost(session, usage) {
  if (!usage) return null;
  const hasTokens = ['prompt_tokens','input_tokens','completion_tokens','output_tokens'].some(key => usage[key] !== undefined && usage[key] !== null);
  const hasOpenRouterCost = session.provider === 'openrouter' && usage.cost !== undefined && usage.cost !== null;
  if (!hasTokens && !hasOpenRouterCost) return null;
  return calculateModelCostInr(session, usage, Number(session.usd_inr_fixed_rate));
}
async function generationCost(id, key) {
  if (!id || !key) return null;
  for (let attempt = 0; attempt < 3; attempt++) {
    if (attempt) await new Promise(resolve => setTimeout(resolve, 1000));
    try {
      const response = await fetch('https://openrouter.ai/api/v1/generation?id=' + encodeURIComponent(id), {
        headers: { Authorization: 'Bearer ' + key }, signal: AbortSignal.timeout(10_000)
      });
      if (!response.ok) continue;
      const payload = await response.json();
      const cost = payload?.data?.total_cost ?? payload?.total_cost ?? payload?.usage?.cost;
      if (cost !== null && cost !== undefined && Number.isFinite(Number(cost))) return Number(cost);
    } catch {}
  }
  return null;
}
async function reconcileCost(session, payload, generationId) {
  const usage = payload?.usage || payload?.response?.usage || null;
  if (session.provider === 'openrouter' && (usage?.cost === undefined || usage?.cost === null)) {
    const usd = await generationCost(generationId, session.provider_api_key);
    if (usd !== null) return modelCost(session, { ...(usage || {}), cost: usd });
  }
  return modelCost(session, usage);
}
async function settle(requestId, cost, generationId, usage, provider, providerRejection = null) {
  await settleBuildSpend({
    request_id: requestId,
    actual_inr: cost ? cost.total_inr : null,
    tax_inr: cost ? cost.tax_inr : 0,
    provider,
    generation_id: generationId,
    prompt_tokens: usage?.prompt_tokens ?? usage?.input_tokens,
    completion_tokens: usage?.completion_tokens ?? usage?.output_tokens,
    provider_rejection: providerRejection
  });
}
async function proxyModels(req, res, session) {
  const requestUrl = new URL(req.url || '/', 'http://localhost');
  requestUrl.searchParams.delete('path');
  const query = requestUrl.searchParams.toString();
  const response = await fetch(session.api_base_url.replace(/\/+$/, '') + '/models' + (query ? '?' + query : ''), {
    headers: { Authorization: 'Bearer ' + session.provider_api_key }, signal: AbortSignal.timeout(20_000)
  });
  const body = await response.arrayBuffer();
  res.statusCode = response.status;
  res.setHeader('Content-Type', response.headers.get('content-type') || 'application/json');
  res.setHeader('Cache-Control', 'private, no-store');
  res.end(Buffer.from(body));
}
async function proxyCompletion(req, res, session, body) {
  rejectUnsupported(body, session);
  const pricing = providerPricing(session);
  const reservation = calculateRequestReservation({
    body, pricing,
    childSpent: Number(session.spent_inr || 0),
    childReserved: Number(session.reserved_inr || 0),
    masterSpent: Number(session.master_spent_inr || 0),
    masterReserved: Number(session.master_reserved_inr || 0),
    childCap: Number(session.child_cap_inr),
    masterCap: Number(session.master_cap_inr)
  });
  const requestId = randomUUID();
  console.info('Build model request limits', JSON.stringify({
    issue_number: session.issue_number, provider: session.provider, model: session.model,
    requested_output_tokens: reservation.requested_output_tokens,
    forwarded_output_tokens: reservation.output_token_limit, currency: 'INR'
  }));
  if (reservation.warning) console.warn('Build budget warning: this request takes usage above 70% of the child or master allowance.');
  const requestBody = { ...reservation.forwardedBody, model: session.provider_model_id };
  await reserveBuildSpend({
    issue_number: Number(session.issue_number), child_key: session.child_key,
    session_id: session.session_id, request_id: requestId, request_hash: requestFingerprint(body),
    reserved_inr: reservation.reservation, model: session.model,
    workflow_run_id: session.workflow_run_id, run_attempt: session.run_attempt
  });

  let upstream;
  const requestStarted = Date.now();
  try {
    upstream = await fetch(session.api_base_url.replace(/\/+$/, '') + '/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + session.provider_api_key, 'Content-Type': 'application/json',
        Accept: body.stream ? 'text/event-stream' : 'application/json'
      },
      body: JSON.stringify(requestBody),
      signal: AbortSignal.timeout(250_000)
    });
  } catch (error) {
    await recordStudioModelHealth(session, false, null, Date.now() - requestStarted).catch(() => {});
    await settle(requestId, null, null, null, session.provider);
    throw new Error('Provider request outcome is unknown. Its INR reservation remains locked and this build is blocked: ' + String(error?.message || error));
  }

  if (!upstream.ok) {
    await recordStudioModelHealth(session, false, upstream.status, Date.now() - requestStarted).catch(() => {});
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch {}
    const generationId = extractGenerationId(payload);
    const cost = await reconcileCost(session, payload, generationId);
    if (!cost && isDefinitiveProviderRejection({ status: upstream.status, payload })) {
      const rejection = { status: upstream.status, message: String(payload?.error?.message || payload?.message || 'Provider rejected request before generation.').slice(0, 500) };
      await settle(requestId, { total_inr: 0, tax_inr: 0 }, null, null, session.provider, rejection);
    } else {
      await settle(requestId, cost, generationId, payload?.usage, session.provider);
    }
    res.statusCode = upstream.status;
    res.setHeader('Content-Type', upstream.headers.get('content-type') || 'application/json');
    res.end(text);
    return;
  }

  if (!body.stream) {
    await recordStudioModelHealth(session, true, upstream.status, Date.now() - requestStarted).catch(() => {});
    const text = await upstream.text();
    let payload; try { payload = JSON.parse(text); } catch { payload = null; }
    const generationId = extractGenerationId(payload);
    const cost = await reconcileCost(session, payload, generationId);
    await settle(requestId, cost, generationId, payload?.usage, session.provider);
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
  let buffer = '', generationId = null, usage = null;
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
        if (payload.usage) usage = { ...(usage || {}), ...payload.usage };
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
    if (buffer.trim()) { const last = buffer; buffer = ''; consume(last + '\n\n'); }
  } catch (error) {
    await recordStudioModelHealth(session, false, upstream.status, Date.now() - requestStarted).catch(() => {});
    await settle(requestId, null, generationId, usage, session.provider);
    if (!res.destroyed) res.end();
    throw error;
  }
  await recordStudioModelHealth(session, true, upstream.status, Date.now() - requestStarted).catch(() => {});
  const cost = await reconcileCost(session, { usage }, generationId);
  await settle(requestId, cost, generationId, usage, session.provider);
  if (!res.destroyed) res.end();
}

export async function handleOpenRouterGateway(req, res, route) {
  res.setHeader('Cache-Control', 'private, no-store');
  try {
    const token = bearer(req);
    if (!token) return sendJson(res, 401, { error: { message: 'A valid build-scoped gateway token is required.' } });
    const session = await getBuildSessionByToken(token);
    if (!session) return sendJson(res, 401, { error: { message: 'Build gateway session is expired or revoked.' } });
    if (route === 'models' && req.method === 'GET') return await proxyModels(req, res, session);
    if (route !== 'chat/completions' || req.method !== 'POST') return sendJson(res, 404, { error: { message: 'Unsupported gateway route.' } });
    const raw = await readBody(req);
    let body;
    try { body = JSON.parse(raw); } catch { return sendJson(res, 400, { error: { message: 'Invalid JSON request body.' } }); }
    await proxyCompletion(req, res, session, body);
  } catch (error) {
    const message = String(error?.message || 'Studio inference gateway failed.');
    const status = /duplicate/i.test(message) ? 409 : /budget|threshold|blocked|approval|over.?budget|in flight|unknown|reservation/i.test(message) ? 402 : 502;
    if (!res.headersSent) sendJson(res, status, { error: { message } });
    else if (!res.destroyed) res.end();
  }
}
