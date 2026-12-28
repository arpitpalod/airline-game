const API = 'https://openrouter.ai/api/v1';
function managementKey() {
  const value = process.env.OPENROUTER_MANAGEMENT_KEY;
  if (!value) throw new Error('OPENROUTER_MANAGEMENT_KEY must be configured in Vercel Production to create provider-limited build keys.');
  return value;
}
export async function createOpenRouterBuildKey({ issue_number, child_key = 'execution', workflow_run_id, run_attempt } = {}) {
  const expiresAt = new Date(Date.now() + 2 * 60 * 60 * 1000).toISOString();
  const response = await fetch(API + '/keys', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + managementKey(), 'Content-Type': 'application/json' },
    body: JSON.stringify({
      name: 'airline-game-build-' + issue_number + '-' + child_key + '-run-' + workflow_run_id + '-' + run_attempt,
      limit: 0.25,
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
    throw new Error('OpenRouter could not create a temporary $0.25 child-task key (' + response.status + ').');
  }
  return { key, hash, expires_at: expiresAt };
}
