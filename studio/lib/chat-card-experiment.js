// Shared experiment contract. Strategy implementations must use the same measurement units.
export const CHAT_CARD_STRATEGIES = Object.freeze(['workflow', 'generalists', 'artifact']);
export function parseCardStrategy(value = 'workflow') {
  if (!CHAT_CARD_STRATEGIES.includes(value)) throw new Error('Unknown chat-card strategy.');
  return value;
}
// Never treat missing provider usage as zero; comparisons must expose incomplete measurements.
export function summarizeCardRun({ strategy, elapsedMs, calls = [], cards = [], outcome, cache = 'unknown' }) {
  parseCardStrategy(strategy);
  if (!Number.isFinite(elapsedMs) || elapsedMs < 0) throw new Error('Invalid elapsed time.');
  if (!['complete', 'questions', 'blocked', 'failed'].includes(outcome)) throw new Error('Invalid outcome.');
  if (!['cold', 'warm', 'unknown'].includes(cache)) throw new Error('Invalid cache state.');
  const sum = key => calls.every(c => Number.isFinite(c[key]) && c[key] >= 0)
    ? calls.reduce((n, c) => n + c[key], 0) : null;
  return { strategy, outcome, cache, elapsed_ms: elapsedMs, model_calls: calls.length,
    input_tokens: sum('input_tokens'), output_tokens: sum('output_tokens'),
    cost_inr: sum('cost_inr'), card_count: cards.length };
}
