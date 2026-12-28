import pg from 'pg';
import { randomUUID } from 'node:crypto';

const { Pool } = pg;
const OWNER = 'studio-owner';
let pool;
function dbPool() {
  const url = process.env.STUDIO_WRITER_URL;
  if (!url) throw new Error('Private build ledger is unavailable: STUDIO_WRITER_URL is not configured.');
  if (!pool) {
    pool = new Pool({
      connectionString: url, ssl: { rejectUnauthorized: false }, max: 2,
      idleTimeoutMillis: 10_000, connectionTimeoutMillis: 8_000,
      statement_timeout: 8_000, query_timeout: 10_000,
      application_name: 'airline-studio-build-ledger'
    });
    pool.on('error', () => {});
  }
  return pool;
}
async function transaction(run) {
  const client = await dbPool().connect();
  let open = false;
  try {
    await client.query('BEGIN');
    open = true;
    await client.query('SET LOCAL ROLE studio_history_access');
    const result = await run(client);
    await client.query('COMMIT');
    open = false;
    return result;
  } catch (error) {
    if (open) try { await client.query('ROLLBACK'); } catch {}
    throw error;
  } finally { client.release(); }
}
const validIssue = n => Number.isSafeInteger(n) && n > 0;
const validChild = value => /^[a-z0-9][a-z0-9_-]{0,63}$/i.test(String(value || ''));
const validUuid = value => /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(String(value || ''));
const round = n => Number(Number(n).toFixed(8));

async function ensureRun(client, issueNumber) {
  await client.query(`
    INSERT INTO studio_private.build_runs (issue_number, owner_key)
    VALUES ($1, $2) ON CONFLICT (issue_number) DO NOTHING
  `, [issueNumber, OWNER]);
  const result = await client.query(`
    SELECT * FROM studio_private.build_runs
    WHERE issue_number = $1 AND owner_key = $2 FOR UPDATE
  `, [issueNumber, OWNER]);
  if (!result.rowCount) throw new Error('Build ledger was not found.');
  return result.rows[0];
}
async function ensureTask(client, runId, childKey) {
  await client.query(`
    INSERT INTO studio_private.build_tasks (build_run_id, child_key)
    VALUES ($1, $2) ON CONFLICT (build_run_id, child_key) DO NOTHING
  `, [runId, childKey]);
  const result = await client.query(`
    SELECT * FROM studio_private.build_tasks
    WHERE build_run_id = $1 AND child_key = $2 FOR UPDATE
  `, [runId, childKey]);
  return result.rows[0];
}
async function snapshotRows(client, issueNumber, childKey) {
  const runResult = await client.query(`
    SELECT id, issue_number, master_cap_usd::float8, master_spent_usd::float8,
      master_reserved_usd::float8, status, created_at, updated_at
    FROM studio_private.build_runs WHERE issue_number=$1 AND owner_key=$2
  `, [issueNumber, OWNER]);
  if (!runResult.rowCount) return { run: null, task: null, generations: [] };
  const run = runResult.rows[0];
  const taskResult = await client.query(`
    SELECT id, child_key, child_cap_usd::float8, spent_usd::float8,
      reserved_usd::float8, status, created_at, updated_at
    FROM studio_private.build_tasks WHERE build_run_id=$1 AND child_key=$2
  `, [run.id, childKey]);
  const generations = await client.query(`
    SELECT request_id, generation_id, model, workflow_run_id, run_attempt,
      reserved_usd::float8, actual_usd::float8, status, prompt_tokens,
      completion_tokens, started_at, settled_at
    FROM studio_private.build_generations
    WHERE build_run_id=$1 ORDER BY started_at DESC LIMIT 50
  `, [run.id]);
  return { run, task: taskResult.rows[0] || null, generations: generations.rows };
}

export async function getBuildLedger({ issue_number, child_key = 'execution' }) {
  if (!validIssue(issue_number) || !validChild(child_key)) throw new Error('Invalid build ledger identity.');
  return transaction(async client => {
    const run = await ensureRun(client, issue_number);
    const task = await ensureTask(client, run.id, child_key);
    const data = await snapshotRows(client, issue_number, child_key);
    return data;
  });
}

export async function reserveBuildSpend(input) {
  const issueNumber = Number(input?.issue_number);
  const childKey = input?.child_key || 'execution';
  const requestId = input?.request_id;
  const amount = Number(input?.reserved_usd);
  const model = String(input?.model || '').slice(0, 200);
  if (!validIssue(issueNumber) || !validChild(childKey) || !validUuid(requestId)
    || !Number.isFinite(amount) || amount <= 0 || amount > 0.50 || !model) throw new Error('Invalid model-cost reservation.');
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    const duplicate = await client.query('SELECT status, reserved_usd::float8 FROM studio_private.build_generations WHERE request_id=$1', [requestId]);
    if (duplicate.rowCount) return snapshotRows(client, issueNumber, childKey);
    if (['blocked_usage_unknown','over_budget','approval_required'].includes(run.status)
      || ['blocked_usage_unknown','over_budget','approval_required'].includes(task.status)) {
      throw new Error('Build budget is blocked (' + run.status + '/' + task.status + '). Owner approval or usage reconciliation is required.');
    }
    const masterUsed = Number(run.master_spent_usd) + Number(run.master_reserved_usd);
    const childUsed = Number(task.spent_usd) + Number(task.reserved_usd);
    if (masterUsed + amount > Number(run.master_cap_usd) * 0.85 + 1e-8
      || childUsed + amount > Number(task.child_cap_usd) * 0.85 + 1e-8) {
      throw new Error('The 85% budget approval threshold has been reached. No model request was authorised.');
    }
    const taskUpdate = await client.query(`
      UPDATE studio_private.build_tasks
      SET reserved_usd=reserved_usd+$2, status='active', updated_at=now()
      WHERE id=$1 RETURNING id
    `, [task.id, amount]);
    await client.query(`
      UPDATE studio_private.build_runs
      SET master_reserved_usd=master_reserved_usd+$2, status='active', updated_at=now()
      WHERE id=$1
    `, [run.id, amount]);
    await client.query(`
      INSERT INTO studio_private.build_generations
        (build_run_id, task_id, request_id, model, workflow_run_id, run_attempt, reserved_usd, metadata)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb)
    `, [run.id, task.id, requestId, model, Number(input.workflow_run_id) || null, Number(input.run_attempt) || null, amount,
      JSON.stringify({ source: 'opencode-budget-gateway' })]);
    return snapshotRows(client, issueNumber, childKey);
  });
}

export async function settleBuildSpend(input) {
  const requestId = input?.request_id;
  if (!validUuid(requestId)) throw new Error('Invalid model-cost request id.');
  const generationId = typeof input.generation_id === 'string' ? input.generation_id.slice(0, 200) : null;
  const actual = input.actual_usd == null ? null : Number(input.actual_usd);
  if (actual !== null && (!Number.isFinite(actual) || actual < 0 || actual > 1000000)) throw new Error('Invalid settled model cost.');
  return transaction(async client => {
    const found = await client.query(`
      SELECT g.*, r.issue_number, t.child_key
      FROM studio_private.build_generations g
      JOIN studio_private.build_runs r ON r.id=g.build_run_id
      JOIN studio_private.build_tasks t ON t.id=g.task_id
      WHERE g.request_id=$1 FOR UPDATE OF g, r, t
    `, [requestId]);
    if (!found.rowCount) throw new Error('Model-cost reservation not found.');
    const generation = found.rows[0];
    if (generation.status !== 'reserved') return snapshotRows(client, generation.issue_number, generation.child_key);
    if (actual === null) {
      await client.query(`
        UPDATE studio_private.build_generations SET status='usage_unknown', generation_id=$2,
          prompt_tokens=$3, completion_tokens=$4, metadata=metadata || $5::jsonb
        WHERE request_id=$1
      `, [requestId, generationId, Number(input.prompt_tokens) || null, Number(input.completion_tokens) || null,
        JSON.stringify({ usage_note: 'Provider usage could not be reconciled; reservation retained.' })]);
      await client.query(`
        UPDATE studio_private.build_tasks SET status='blocked_usage_unknown', updated_at=now() WHERE id=$1
      `, [generation.task_id]);
      await client.query(`
        UPDATE studio_private.build_runs SET status='blocked_usage_unknown', updated_at=now() WHERE id=$1
      `, [generation.build_run_id]);
      return snapshotRows(client, generation.issue_number, generation.child_key);
    }
    const reserved = Number(generation.reserved_usd);
    await client.query(`
      UPDATE studio_private.build_generations SET status='settled', generation_id=$2, actual_usd=$3,
        prompt_tokens=$4, completion_tokens=$5, settled_at=now(),
        metadata=metadata || $6::jsonb
      WHERE request_id=$1
    `, [requestId, generationId, round(actual), Number(input.prompt_tokens) || null, Number(input.completion_tokens) || null,
      JSON.stringify({ reservation_overrun: actual > reserved + 0.00000001 })]);
    await client.query(`
      UPDATE studio_private.build_tasks
      SET reserved_usd=GREATEST(0,reserved_usd-$2), spent_usd=spent_usd+$3, updated_at=now()
      WHERE id=$1
    `, [generation.task_id, reserved, round(actual)]);
    await client.query(`
      UPDATE studio_private.build_runs
      SET master_reserved_usd=GREATEST(0,master_reserved_usd-$2),
          master_spent_usd=master_spent_usd+$3, updated_at=now()
      WHERE id=$1
    `, [generation.build_run_id, reserved, round(actual)]);
    const state = await snapshotRows(client, generation.issue_number, generation.child_key);
    const runUsed = Number(state.run.master_spent_usd) + Number(state.run.master_reserved_usd);
    const taskUsed = Number(state.task.spent_usd) + Number(state.task.reserved_usd);
    const runStatus = runUsed > Number(state.run.master_cap_usd) ? 'over_budget'
      : runUsed >= Number(state.run.master_cap_usd) * 0.85 ? 'approval_required' : 'active';
    const taskStatus = taskUsed > Number(state.task.child_cap_usd) ? 'over_budget'
      : taskUsed >= Number(state.task.child_cap_usd) * 0.85 ? 'approval_required' : 'active';
    await client.query('UPDATE studio_private.build_runs SET status=$2, updated_at=now() WHERE id=$1', [generation.build_run_id, runStatus]);
    await client.query('UPDATE studio_private.build_tasks SET status=$2, updated_at=now() WHERE id=$1', [generation.task_id, taskStatus]);
    return snapshotRows(client, generation.issue_number, generation.child_key);
  });
}

export async function finalizeBuildLedger(input) {
  const issueNumber = Number(input?.issue_number);
  const childKey = input?.child_key || 'execution';
  if (!validIssue(issueNumber) || !validChild(childKey)) throw new Error('Invalid build ledger identity.');
  const outcome = input.outcome === 'success' ? 'completed' : 'failed';
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    if (!['blocked_usage_unknown','over_budget','approval_required'].includes(run.status)) {
      await client.query('UPDATE studio_private.build_runs SET status=$2, updated_at=now() WHERE id=$1', [run.id, outcome]);
    }
    if (!['blocked_usage_unknown','over_budget','approval_required'].includes(task.status)) {
      await client.query('UPDATE studio_private.build_tasks SET status=$2, updated_at=now() WHERE id=$1', [task.id, outcome]);
    }
    return snapshotRows(client, issueNumber, childKey);
  });
}
