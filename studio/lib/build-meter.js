import { BUILD_BUDGETS } from './build-governance.js';

const money = value => Math.round((Number(value) + Number.EPSILON) * 1e6) / 1e6;
const number = value => {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : null;
};

export function extractSettledCost(payload) {
  const value = payload?.usage?.cost ?? payload?.response?.usage?.cost
    ?? payload?.data?.total_cost ?? payload?.total_cost;
  return number(value);
}

export function extractGenerationId(payload) {
  return typeof payload?.id === 'string' && payload.id.trim() ? payload.id.trim()
    : typeof payload?.data?.id === 'string' && payload.data.id.trim() ? payload.data.id.trim() : null;
}

export function calculateRequestReservation({
  body, pricing, childSpent = 0, childReserved = 0, masterSpent = 0, masterReserved = 0,
  childCap = BUILD_BUDGETS.child_hard_cap, masterCap = BUILD_BUDGETS.master_hard_cap,
  safetyOverheadTokens = 8192
} = {}) {
  if (!body || typeof body !== 'object' || typeof body.model !== 'string' || !body.model) throw new Error('A model is required.');
  if (!Array.isArray(body.messages) || body.messages.length === 0) throw new Error('Only chat-completion requests with messages are supported.');
  const contentParts = body.messages.flatMap(message => Array.isArray(message.content) ? message.content : []);
  if (contentParts.some(part => !part || typeof part !== 'object' || part.type !== 'text')) throw new Error('Only text model requests are supported by this budget gateway.');
  if (!pricing || number(pricing.prompt) === null || number(pricing.completion) === null) throw new Error('No verified prompt/completion pricing is available for this model. Request blocked.');
  if (body.models || body.route || body.plugins?.length) throw new Error('Fallback model lists, routing overrides and billable plugins are not allowed through the budget gateway.');
  if (body.provider?.allow_fallbacks === true) throw new Error('Provider fallbacks are disabled by the build budget gateway.');
  if (body.provider && Object.keys(body.provider).some(key => key !== 'allow_fallbacks')) throw new Error('Provider selection overrides are not allowed through the budget gateway.');
  if (body.modalities?.some?.(m => m !== 'text')) throw new Error('Only text model requests are supported by this budget gateway.');
  const serialised = JSON.stringify(body);
  // UTF-8 bytes are a conservative upper bound for tokenizer byte pieces;
  // add fixed overhead for provider-side message framing and tool wrappers.
  const inputUpperBound = Buffer.byteLength(serialised, 'utf8') + safetyOverheadTokens;
  const promptRate = Math.max(number(pricing.prompt), number(pricing.input_cache_write) ?? 0);
  const completionRate = Math.max(number(pricing.completion), number(pricing.internal_reasoning) ?? 0);
  const requestFee = number(pricing.request) ?? 0;
  const promptUpperCost = inputUpperBound * promptRate + requestFee;
  const childUsed = Number(childSpent) + Number(childReserved);
  const masterUsed = Number(masterSpent) + Number(masterReserved);
  const available = Math.max(0, Math.min(
    childCap - childUsed, masterCap - masterUsed,
    childCap * BUILD_BUDGETS.approval_required_at - childUsed,
    masterCap * BUILD_BUDGETS.approval_required_at - masterUsed
  ));
  if (promptUpperCost >= available) throw new Error('Budget approval threshold reached before this request. No model request was sent.');
  const requestedOutput = Number(body.max_tokens ?? body.max_completion_tokens ?? 4096);
  if (!Number.isFinite(requestedOutput) || requestedOutput < 1) throw new Error('Invalid max_tokens value.');
  const affordableOutput = completionRate > 0 ? Math.floor((available - promptUpperCost) / completionRate) : requestedOutput;
  const outputLimit = Math.min(requestedOutput, affordableOutput);
  if (outputLimit < 1) throw new Error('Insufficient remaining budget for even one output token. No model request was sent.');
  const reserve = money(promptUpperCost + outputLimit * completionRate);
  const childProjected = childUsed + reserve;
  const masterProjected = masterUsed + reserve;
  if (reserve > childCap - childUsed + 1e-9 || reserve > masterCap - masterUsed + 1e-9) throw new Error('Request reservation exceeds the child or master hard cap.');
  if (childProjected > childCap * BUILD_BUDGETS.approval_required_at + 1e-9
    || masterProjected > masterCap * BUILD_BUDGETS.approval_required_at + 1e-9) throw new Error('Request would cross the 85% approval threshold. No model request was sent.');
  const forwardedBody = { ...body, max_tokens: outputLimit };
  delete forwardedBody.max_completion_tokens;
  forwardedBody.provider = { ...(forwardedBody.provider || {}), allow_fallbacks: false };
  if (forwardedBody.stream) forwardedBody.stream_options = { ...(forwardedBody.stream_options || {}), include_usage: true };
  return {
    forwardedBody, reservation: reserve, input_upper_bound_tokens: inputUpperBound,
    output_token_limit: outputLimit,
    projected_usage_ratio: Math.max(childProjected / childCap, masterProjected / masterCap),
    warning: childProjected >= childCap * BUILD_BUDGETS.warning_at || masterProjected >= masterCap * BUILD_BUDGETS.warning_at
  };
}

export function createRunLedger({ issueNumber, model, childId = 'execution' } = {}) {
  return {
    version: 1,
    issue_number: issueNumber,
    model,
    child_id: childId,
    child_cap_usd: BUILD_BUDGETS.child_hard_cap,
    master_cap_usd: BUILD_BUDGETS.master_hard_cap,
    warning_threshold: BUILD_BUDGETS.warning_at,
    approval_threshold: BUILD_BUDGETS.approval_required_at,
    status: 'running',
    spent_usd: 0,
    reserved_usd: 0,
    requests: [],
    updated_at: new Date().toISOString()
  };
}

export function reconcileLedger(ledger, requestId, actualCost, generationId = null) {
  const request = ledger.requests.find(item => item.request_id === requestId);
  if (!request) throw new Error('Unknown budget reservation.');
  if (actualCost === null || actualCost === undefined) {
    request.status = 'usage_unknown';
    request.actual_usd = null;
    request.generation_id = generationId || request.generation_id || null;
    ledger.status = 'blocked_usage_unknown';
    ledger.updated_at = new Date().toISOString();
    return ledger;
  }
  const actual = number(actualCost);
  if (actual === null) throw new Error('Invalid settled OpenRouter cost.');
  ledger.reserved_usd = money(Math.max(0, ledger.reserved_usd - request.reserved_usd));
  ledger.spent_usd = money(ledger.spent_usd + actual);
  request.actual_usd = money(actual);
  request.generation_id = generationId || request.generation_id || null;
  request.status = 'settled';
  request.settled_at = new Date().toISOString();
  if (actual > request.reserved_usd + 1e-6) request.reservation_overrun = true;
  if (ledger.spent_usd > ledger.child_cap_usd || ledger.spent_usd > ledger.master_cap_usd) ledger.status = 'over_budget';
  ledger.updated_at = new Date().toISOString();
  return ledger;
}

export function ledgerPublicView(ledger) {
  return {
    version: ledger.version, issue_number: ledger.issue_number, model: ledger.model,
    child_id: ledger.child_id, child_cap_usd: ledger.child_cap_usd, master_cap_usd: ledger.master_cap_usd,
    status: ledger.status, spent_usd: ledger.spent_usd, reserved_usd: ledger.reserved_usd,
    remaining_child_usd: money(Math.max(0, ledger.child_cap_usd - ledger.spent_usd - ledger.reserved_usd)),
    remaining_master_usd: money(Math.max(0, ledger.master_cap_usd - ledger.spent_usd - ledger.reserved_usd)),
    requests: ledger.requests.map(({ request_id, model, generation_id, reserved_usd, actual_usd, status, prompt_tokens, completion_tokens, started_at, settled_at, reservation_overrun }) => ({
      request_id, model, generation_id, reserved_usd, actual_usd, status, prompt_tokens, completion_tokens, started_at, settled_at, reservation_overrun: !!reservation_overrun
    })),
    updated_at: ledger.updated_at
  };
}
