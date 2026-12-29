import { createHash } from 'node:crypto';
import { BUILD_BUDGETS } from './build-governance.js';

export const MAX_BUILD_OUTPUT_TOKENS = 16384;

const money = value => Math.round((Number(value) + Number.EPSILON) * 1e6) / 1e6;
const number = value => {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : null;
};

export function requestFingerprint(body) {
  return createHash('sha256').update(JSON.stringify(body)).digest('hex');
}

export function extractSettledCost(payload) {
  const value = payload?.usage?.cost ?? payload?.response?.usage?.cost
    ?? payload?.data?.total_cost ?? payload?.total_cost;
  return number(value);
}

export function isDefinitiveProviderRejection({ status, payload } = {}) {
  if (Number(status) !== 402) return false;
  if (extractGenerationId(payload) || extractSettledCost(payload) !== null) return false;
  const message = String(payload?.error?.message || payload?.message || '').toLowerCase();
  return /insufficient|more credits|fewer max_tokens|cannot afford|credit limit|key.{0,30}limit/.test(message);
}

export function extractGenerationId(payload) {
  return typeof payload?.id === 'string' && payload.id.trim() ? payload.id.trim()
    : typeof payload?.data?.id === 'string' && payload.data.id.trim() ? payload.data.id.trim()
    : typeof payload?.response?.id === 'string' && payload.response.id.trim() ? payload.response.id.trim() : null;
}

export function calculateRequestReservation({
  body, pricing, childSpent = 0, childReserved = 0, masterSpent = 0, masterReserved = 0,
  childCap = BUILD_BUDGETS.child_hard_cap, masterCap = BUILD_BUDGETS.master_hard_cap,
  safetyOverheadTokens = 1024, trialMode = false
} = {}) {
  if (!body || typeof body !== 'object' || typeof body.model !== 'string' || !body.model) throw new Error('A model is required.');
  if (!Array.isArray(body.messages) || body.messages.length === 0) throw new Error('Only chat-completion requests with messages are supported.');
  const contentParts = body.messages.flatMap(message => Array.isArray(message.content) ? message.content : []);
  if (contentParts.some(part => !part || typeof part !== 'object' || part.type !== 'text')) throw new Error('Only text model requests are supported by this budget gateway.');
  if (!trialMode && (!pricing || number(pricing.prompt) === null || number(pricing.completion) === null)) throw new Error('No verified prompt/completion pricing is available for this model. Request blocked.');
  if (body.models || body.route || body.plugins?.length) throw new Error('Fallback model lists, routing overrides and billable plugins are not allowed through the budget gateway.');
  if (body.provider?.allow_fallbacks === true) throw new Error('Provider fallbacks are disabled by the build budget gateway.');
  if (body.provider && Object.keys(body.provider).some(key => key !== 'allow_fallbacks')) throw new Error('Provider selection overrides are not allowed through the budget gateway.');
  if (body.modalities?.some?.(m => m !== 'text')) throw new Error('Only text model requests are supported by this budget gateway.');
  const serialised = JSON.stringify(body);
  if (trialMode) {
    const requestedOutput = Number(body.max_tokens ?? body.max_completion_tokens ?? 4096);
    if (!Number.isFinite(requestedOutput) || requestedOutput < 1) throw new Error('Invalid max_tokens value.');
    const outputLimit = Math.min(requestedOutput, MAX_BUILD_OUTPUT_TOKENS);
    const forwardedBody = { ...body, max_tokens: outputLimit };
    delete forwardedBody.max_completion_tokens;
    forwardedBody.provider = { ...(forwardedBody.provider || {}), allow_fallbacks: false };
    if (forwardedBody.stream) forwardedBody.stream_options = { ...(forwardedBody.stream_options || {}), include_usage: true };
    return { forwardedBody, reservation: 0, input_upper_bound_tokens: null, output_token_limit: outputLimit, requested_output_tokens: requestedOutput, projected_usage_ratio: null, warning: false, trial_mode: true };
  }
  // OpenRouter does not expose a preflight tokenizer endpoint. UTF-8 bytes
  // are not tokens: treating every byte as a token grossly over-reserves
  // ordinary JSON/tool prompts. Use a conservative 3:1 byte/token estimate
  // plus explicit framing overhead; actual native-token usage is reconciled
  // after every response and the provider key still enforces the hard cap.
  const inputUpperBound = Math.ceil(Buffer.byteLength(serialised, 'utf8') / 3) + safetyOverheadTokens;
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
  const outputLimit = Math.min(requestedOutput, affordableOutput, MAX_BUILD_OUTPUT_TOKENS);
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
    output_token_limit: outputLimit, requested_output_tokens: requestedOutput,
    projected_usage_ratio: Math.max(childProjected / childCap, masterProjected / masterCap),
    warning: childProjected >= childCap * BUILD_BUDGETS.warning_at || masterProjected >= masterCap * BUILD_BUDGETS.warning_at
  };
}

