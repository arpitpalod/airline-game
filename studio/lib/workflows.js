import { gh } from './core.js';

const MAX_RUN_ID = Number.MAX_SAFE_INTEGER;

/**
 * Request cancellation of one workflow run in this repository.
 * The caller must provide an explicit confirmation token and a reason.
 */
export async function cancelWorkflowRun({ run_id, confirmation, reason }) {
  if (!Number.isSafeInteger(run_id) || run_id < 1 || run_id > MAX_RUN_ID) {
    throw new Error('Pass a valid GitHub Actions run ID.');
  }
  if (confirmation !== 'CANCEL') {
    throw new Error('Cancellation requires confirmation: set confirmation to CANCEL.');
  }
  const why = String(reason || '').trim();
  if (why.length < 5 || why.length > 300) {
    throw new Error('Provide a cancellation reason between 5 and 300 characters.');
  }

  const before = await gh('/actions/runs/' + run_id);
  if (!['queued', 'in_progress'].includes(before.status)) {
    throw new Error(
      'Run ' + run_id + ' is not cancellable (status: ' + String(before.status || 'unknown') +
      ', conclusion: ' + String(before.conclusion || 'none') + '). No action was taken.'
    );
  }

  await gh('/actions/runs/' + run_id + '/cancel', 'POST');
  const after = await gh('/actions/runs/' + run_id);

  return {
    run_id,
    name: before.name || null,
    workflow_id: before.workflow_id || null,
    url: before.html_url || null,
    reason: why,
    cancellation_requested: true,
    status_after_request: after.status || 'unknown',
    conclusion: after.conclusion || null,
    note: after.status === 'completed' && after.conclusion === 'cancelled'
      ? 'GitHub confirms the run is cancelled.'
      : 'GitHub accepted the cancellation request. The run may take a short time to reach completed/cancelled.'
  };
}
