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

export function compileValidatedPlan(plan) {
  if (!Array.isArray(plan?.children) || !plan.children.length) throw new Error('A validated plan is required.');
  return { bundle: plan.title || 'Build plan', cards: plan.children.map((c, i) => ({
    title: c.deliverable, what: c.objective, task: c.objective + '\\nDeliverable: ' + c.deliverable + '\\nAcceptance: ' + c.acceptance_criteria,
    risk: 'Review the validated scope and dependencies before building.',
    acceptance_criteria: c.acceptance_criteria, estimated_cost: c.estimated_cost,
    child_key: c.id, order: i, allowed_files: [...c.allowed_files],
    dependencies: [...(c.dependencies || [])], database: c.database === true, size: 2
  })) };
}
export function strategyInstruction(strategy) {
  parseCardStrategy(strategy);
  return {
    workflow: 'WORKFLOW: follow investigation, clarification, validated planning, then structured cards in order. Do not skip required gates.',
    generalists: 'GENERALISTS: delegate investigation objectives to general-purpose workers, not fixed specialists. Workers share the same read-only capabilities and evidence; synthesize findings and resolve conflicts before planning. Use investigate_capability for focused tasks; do not repeat searches already covered.',
    artifact: 'ARTIFACT: build a canonical structured plan as the intermediate artifact. Validate it using validate_build_plan even for a single card. The Studio compiles validated children into cards; preserve all constraints in the plan. Do not propose cards directly.'
  }[strategy];
}
