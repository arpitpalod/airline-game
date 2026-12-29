const API = 'https://openrouter.ai/api/v1';
export function remainingChildBudget(task) {
  const cap = Number(task?.child_cap_usd), spent = Number(task?.spent_usd), reserved = Number(task?.reserved_usd);
  if (![cap, spent, reserved].every(Number.isFinite) || cap <= 0 || spent < 0 || reserved < 0) return 0;
  return Math.max(0, Math.floor((cap - spent - reserved) * 1e6) / 1e6);
}
function managementKey() {
  const value = process.env.OPENROUTER_MANAGEMENT_KEY;
  if (!value) throw new Error('OPENROUTER_MANAGEMENT_KEY must be configured in Vercel Production to create provider-limited build keys.');
  return value;
}
export async function createOpenRouterBuildKey({ issue_number, child_key = 'execution', workflow_run_id, run_attempt, limitUsd } = {}) {
  if (!Number.isFinite(Number(limitUsd)) || Number(limitUsd) <= 0 || Number(limitUsd) > 0.25) throw new Error('A positive remaining child budget no greater than $0.25 is required for the temporary provider key.');
  const expiresAt = new Date(Date.now() + 2 * 60 * 60 * 1000).toISOString();
  const response = await fetch(API + '/keys', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + managementKey(), 'Content-Type': 'application/json' },
    body: JSON.stringify({
      name: 'airline-game-build-' + issue_number + '-' + child_key + '-run-' + workflow_run_id + '-' + run_attempt,
      limit: Number(limitUsd),
      limit_reset: null,
      include_byok_in_limit: true,
      expires_at: expiresAt
    }),
    signal: AbortSignal.timeout(15_000)
  });
  const payload = await response.json().catch(() => ({}));
  const key = payload.key ?? payload.data?.key;
  const hash = payload.data?.hash ?? payload.hash;
  if (!response.ok || typeof key !== 'string' || typeof hash !== 'string') {
    throw new Error('OpenRouter could not create a temporary child-task key within its remaining budget (' + response.status + ').');
  }
  return { key, hash, expires_at: expiresAt };
}
