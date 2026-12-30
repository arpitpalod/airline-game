import pg from 'pg';
import { createHash, randomUUID } from 'node:crypto';
import { getStudioModel, resolveStudioModelRef } from './provider-registry.js';
import { BUILD_BUDGETS } from './build-governance.js';

const { Pool } = pg;
const OWNER = 'studio-owner';
let pool;
function dbPool() {
  const url = process.env.STUDIO_WRITER_URL;
  if (!url) throw new Error('Private build ledger is unavailable: STUDIO_WRITER_URL is not configured.');
  if (!pool) {
    pool = new Pool({
      connectionString: url, ssl: { rejectUnauthorized: false }, max: 3,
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
const tokenHash = token => createHash('sha256').update(String(token || '')).digest('hex');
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
    SELECT id, issue_number, master_cap_inr::float8, master_spent_inr::float8,
      master_reserved_inr::float8, provider_retry_count, status, created_at, updated_at
    FROM studio_private.build_runs WHERE issue_number=$1 AND owner_key=$2
  `, [issueNumber, OWNER]);
  if (!runResult.rowCount) return { run: null, task: null, generations: [] };
  const run = runResult.rows[0];
  run.master_cap_inr = Math.min(Number(run.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
  const taskResult = await client.query(`
    SELECT id, child_key, child_cap_inr::float8, spent_inr::float8,
      reserved_inr::float8, provider_retry_count, status, created_at, updated_at
    FROM studio_private.build_tasks WHERE build_run_id=$1 AND child_key=$2
  `, [run.id, childKey]);
  const task = taskResult.rows[0] || null;
  if (task) task.child_cap_inr = Math.min(Number(task.child_cap_inr), BUILD_BUDGETS.child_hard_cap);
  const generations = await client.query(`
    SELECT request_id, generation_id, model, workflow_run_id, run_attempt,
      reserved_inr::float8, actual_inr::float8, tax_inr::float8, provider, status, prompt_tokens,
      completion_tokens, started_at, settled_at
    FROM studio_private.build_generations
    WHERE build_run_id=$1 ORDER BY started_at DESC LIMIT 50
  `, [run.id]);
  return { run, task, generations: generations.rows };
}


export async function getBuildLedgerOverview(issueNumber) {
  if (!validIssue(issueNumber)) throw new Error('Invalid build ledger identity.');
  return transaction(async client => {
    const runResult = await client.query(
      "SELECT id, issue_number, master_cap_inr::float8, master_spent_inr::float8, master_reserved_inr::float8, provider_retry_count, status, created_at, updated_at FROM studio_private.build_runs WHERE issue_number=$1 AND owner_key=$2",
      [issueNumber, OWNER]
    );
    if (!runResult.rowCount) return { run: null, tasks: [] };
    const run = runResult.rows[0];
    run.master_cap_inr = Math.min(Number(run.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
    const tasks = await client.query(
      "SELECT child_key, child_cap_inr::float8, spent_inr::float8, reserved_inr::float8, provider_retry_count, status, created_at, updated_at FROM studio_private.build_tasks WHERE build_run_id=$1 ORDER BY created_at",
      [run.id]
    );
    const taskRows = tasks.rows.map(task => ({ ...task, child_cap_inr: Math.min(Number(task.child_cap_inr), BUILD_BUDGETS.child_hard_cap) }));
    return { run, tasks: taskRows };
  });
}

export async function getBuildLedger({ issue_number, child_key = 'execution' }) {
  if (!validIssue(issue_number) || !validChild(child_key)) throw new Error('Invalid build ledger identity.');
  return transaction(async client => {
    const run = await ensureRun(client, issue_number);
    await ensureTask(client, run.id, child_key);
    return snapshotRows(client, issue_number, child_key);
  });
}

export async function startBuildSession(input) {
  const issueNumber = Number(input?.issue_number);
  const childKey = input?.child_key || 'execution';
  const token = String(input?.gateway_token || '');
  const runId = Number(input?.workflow_run_id);
  const attempt = Number(input?.run_attempt) || 1;
  if (!validIssue(issueNumber) || !validChild(childKey) || !/^[a-f0-9]{64}$/i.test(token)
    || !Number.isSafeInteger(runId) || runId < 1 || !Number.isSafeInteger(attempt) || attempt < 1
    || typeof input.model !== 'string' || !input.model.trim() || input.model.length > 200) {
    throw new Error('Invalid build gateway session request.');
  }
  const overview = await getBuildLedgerOverview(issueNumber);
  const existingTask = overview.tasks.find(item => item.child_key === childKey);
  const childCap = Math.min(Number(existingTask?.child_cap_inr ?? BUILD_BUDGETS.child_hard_cap), BUILD_BUDGETS.child_hard_cap);
  const masterCap = Math.min(Number(overview.run?.master_cap_inr ?? BUILD_BUDGETS.master_hard_cap), BUILD_BUDGETS.master_hard_cap);
  const childUsed = Number(existingTask?.spent_inr || 0) + Number(existingTask?.reserved_inr || 0);
  const masterUsed = Number(overview.run?.master_spent_inr || 0) + Number(overview.run?.master_reserved_inr || 0);
  const remainingApprovedInr = Math.max(0, Math.min(childCap * 0.85 - childUsed, masterCap * 0.85 - masterUsed));
  const resolvedModelRef = await resolveStudioModelRef(input.model, 'build');
  const modelConfig = await getStudioModel(resolvedModelRef, { mode: 'build', maxBudgetInr: remainingApprovedInr });
  if (!modelConfig.supports_tools) throw new Error('The selected model does not support the tool calling required by OpenCode builds.');
  const provider = modelConfig.provider;
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    await client.query(`
      UPDATE studio_private.build_gateway_sessions SET status='expired', finished_at=now()
      WHERE build_run_id=$1 AND status='active' AND expires_at <= now()
    `, [run.id]);
    const blockedStates = ['blocked_usage_unknown','over_budget','approval_required'];
    if (blockedStates.includes(run.status) || blockedStates.includes(task.status)) {
      throw new Error('Build budget is blocked (' + run.status + '/' + task.status + '). Owner approval or usage reconciliation is required.');
    }
    const hash = tokenHash(token);
    const sessionId = randomUUID();
    const expires = new Date(Date.now() + 2 * 60 * 60 * 1000);
    await client.query(`
      INSERT INTO studio_private.build_gateway_sessions
        (id, build_run_id, task_id, token_hash, model, provider, workflow_run_id, run_attempt, expires_at)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
    `, [sessionId, run.id, task.id, hash, modelConfig.model_ref, provider, runId, attempt, expires]);
    const runCap = Math.min(Number(run.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
    const taskCap = Math.min(Number(task.child_cap_inr), BUILD_BUDGETS.child_hard_cap);
    const runUsed = Number(run.master_spent_inr) + Number(run.master_reserved_inr);
    const taskUsed = Number(task.spent_inr) + Number(task.reserved_inr);
    const runStartStatus = runUsed >= runCap * 0.85 ? 'approval_required' : runUsed >= runCap * 0.70 ? 'warning' : 'active';
    const taskStartStatus = taskUsed >= taskCap * 0.85 ? 'approval_required' : taskUsed >= taskCap * 0.70 ? 'warning' : 'active';
    await client.query('UPDATE studio_private.build_runs SET status=$2, updated_at=now() WHERE id=$1', [run.id, runStartStatus]);
    await client.query('UPDATE studio_private.build_tasks SET status=$2, updated_at=now() WHERE id=$1', [task.id, taskStartStatus]);
    return { session_id: sessionId, expires_at: expires.toISOString(), provider, model: modelConfig.model_ref, provider_model_id: modelConfig.provider_model_id, context_tokens: modelConfig.context_tokens, ...(await snapshotRows(client, issueNumber, childKey)) };
  });
}

export async function getBuildSessionByToken(token) {
  if (typeof token !== 'string' || !/^[a-f0-9]{64}$/i.test(token)) return null;
  const hash = tokenHash(token);
  return transaction(async client => {
    const found = await client.query(`
      SELECT s.id AS session_id, s.model, s.provider, s.workflow_run_id, s.run_attempt, s.expires_at,
        p.api_base_url,
        studio_private.read_studio_provider_secret(p.api_key_secret_name) AS provider_api_key,
        m.model_key, m.provider_model_id, m.input_inr_per_million::float8, m.cached_input_inr_per_million::float8,
        m.output_inr_per_million::float8, p.gst_rate::float8 AS gst_rate, m.rate_includes_gst,
        m.pricing_stale,
        (SELECT setting_value #>> '{}' FROM studio_private.studio_cost_settings WHERE setting_key='usd_inr_fixed_rate')::numeric AS usd_inr_fixed_rate,
        r.issue_number, r.id AS build_run_id, r.master_cap_inr::float8,
        r.master_spent_inr::float8, r.master_reserved_inr::float8, r.status AS run_status,
        t.id AS task_id, t.child_key, t.child_cap_inr::float8,
        t.spent_inr::float8, t.reserved_inr::float8, t.status AS task_status
      FROM studio_private.build_gateway_sessions s
      JOIN studio_private.build_runs r ON r.id=s.build_run_id
      JOIN studio_private.build_tasks t ON t.id=s.task_id
      JOIN studio_private.studio_provider_settings p ON p.provider=s.provider AND p.enabled=true
      JOIN studio_private.studio_model_catalogue m ON m.provider=s.provider
        AND m.model_key=split_part(s.model,'::',2) AND m.enabled=true
      WHERE s.token_hash=$1 AND s.status='active' AND s.expires_at > now()
      LIMIT 1
    `, [hash]);
    if (!found.rowCount) return null;
    const row = found.rows[0];
    if (!row.provider_api_key) return null;
    row.master_cap_inr = Math.min(Number(row.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
    row.child_cap_inr = Math.min(Number(row.child_cap_inr), BUILD_BUDGETS.child_hard_cap);
    return row;
  });
}

export async function reserveBuildSpend(input) {
  const issueNumber = Number(input?.issue_number);
  const childKey = input?.child_key || 'execution';
  const requestId = input?.request_id;
  const requestHash = input?.request_hash;
  const sessionId = input?.session_id;
  const amount = Number(input?.reserved_inr);
  const model = String(input?.model || '').slice(0, 200);
  const modelConfig = await getStudioModel(model);
  if (!validIssue(issueNumber) || !validChild(childKey) || !validUuid(requestId) || !validUuid(sessionId)
    || typeof requestHash !== 'string' || !/^[a-f0-9]{64}$/i.test(requestHash)
    || !Number.isFinite(amount) || amount < 0 || amount > BUILD_BUDGETS.master_hard_cap || !model) throw new Error('Invalid model-cost reservation.');
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    const masterCap = Math.min(Number(run.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
    const childCap = Math.min(Number(task.child_cap_inr), BUILD_BUDGETS.child_hard_cap);
    const session = await client.query(`
      SELECT id, model, provider, workflow_run_id, run_attempt FROM studio_private.build_gateway_sessions
      WHERE id=$1 AND build_run_id=$2 AND task_id=$3 AND status='active' AND expires_at>now()
      FOR UPDATE
    `, [sessionId, run.id, task.id]);
    if (!session.rowCount) throw new Error('Build gateway session has expired or been revoked.');
    const duplicate = await client.query(`
      SELECT status FROM studio_private.build_generations
      WHERE build_run_id=$1 AND request_hash=$2 AND started_at > now() - interval '15 minutes'
      ORDER BY started_at DESC LIMIT 1
    `, [run.id, requestHash]);
    if (duplicate.rowCount) throw new Error('Duplicate model request suppressed to prevent a repeated billable retry.');
    const duplicateId = await client.query('SELECT status FROM studio_private.build_generations WHERE request_id=$1', [requestId]);
    if (duplicateId.rowCount) return snapshotRows(client, issueNumber, childKey);
    const inFlight = await client.query(`
      SELECT request_id FROM studio_private.build_generations
      WHERE build_run_id=$1 AND status='reserved' LIMIT 1 FOR UPDATE
    `, [run.id]);
    if (inFlight.rowCount) throw new Error('Another model request is still in flight for this build. Wait for it to settle before continuing.');
    if (Number(input.attempt) > 1 && Number(task.provider_retry_count || 0) >= 2) {
      throw new Error('The two automatic fallback retries for this child have been exhausted.');
    }
    const blockedStates = ['blocked_usage_unknown','over_budget','approval_required'];
    if (blockedStates.includes(run.status) || blockedStates.includes(task.status)) {
      throw new Error('Build budget is blocked (' + run.status + '/' + task.status + '). Owner approval or usage reconciliation is required.');
    }
    const masterUsed = Number(run.master_spent_inr) + Number(run.master_reserved_inr);
    const childUsed = Number(task.spent_inr) + Number(task.reserved_inr);
    if (masterUsed >= masterCap * 0.85 - 1e-8
      || childUsed >= childCap * 0.85 - 1e-8
      || masterUsed + amount > masterCap * 0.85 + 1e-8
      || childUsed + amount > childCap * 0.85 + 1e-8) {
      throw new Error('The 85% budget approval threshold has been reached. No model request was authorised.');
    }
    const childProjected = childUsed + amount;
    const masterProjected = masterUsed + amount;
    await client.query('UPDATE studio_private.build_tasks SET reserved_inr=reserved_inr+$2, status=$3, provider_retry_count=provider_retry_count+$4, updated_at=now() WHERE id=$1', [task.id, amount, childProjected >= childCap * 0.70 ? 'warning' : 'active', Number(input.attempt) > 1 ? 1 : 0]);
    await client.query('UPDATE studio_private.build_runs SET master_reserved_inr=master_reserved_inr+$2, status=$3, updated_at=now() WHERE id=$1', [run.id, amount, masterProjected >= masterCap * 0.70 ? 'warning' : 'active']);
    await client.query(`
      INSERT INTO studio_private.build_generations
        (build_run_id, task_id, session_id, request_id, request_hash, model, provider, workflow_run_id, run_attempt, reserved_inr, metadata)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11::jsonb)
    `, [run.id, task.id, sessionId, requestId, requestHash, model, modelConfig.provider, session.rows[0].workflow_run_id,
      session.rows[0].run_attempt, amount, JSON.stringify({ source: 'studio-provider-neutral-inr-gateway', fallback_attempt: Number(input.attempt) || 1 })]);
    return snapshotRows(client, issueNumber, childKey);
  });
}

export async function settleBuildSpend(input) {
  const requestId = input?.request_id;
  if (!validUuid(requestId)) throw new Error('Invalid model-cost request id.');
  const generationId = typeof input.generation_id === 'string' ? input.generation_id.slice(0, 200) : null;
  const actual = input.actual_inr == null ? null : Number(input.actual_inr);
  const tax = Number(input.tax_inr) || 0;
  if (actual !== null && (!Number.isFinite(actual) || actual < 0 || actual > 1000000 || !Number.isFinite(tax) || tax < 0 || tax > actual)) throw new Error('Invalid settled model cost.');
  return transaction(async client => {
    const identity = await client.query(`
      SELECT build_run_id, task_id FROM studio_private.build_generations WHERE request_id=$1
    `, [requestId]);
    if (!identity.rowCount) throw new Error('Model-cost reservation not found.');
    const runResult = await client.query(`
      SELECT issue_number FROM studio_private.build_runs WHERE id=$1 FOR UPDATE
    `, [identity.rows[0].build_run_id]);
    const taskResult = await client.query(`
      SELECT child_key FROM studio_private.build_tasks WHERE id=$1 FOR UPDATE
    `, [identity.rows[0].task_id]);
    const found = await client.query(`
      SELECT * FROM studio_private.build_generations WHERE request_id=$1 FOR UPDATE
    `, [requestId]);
    if (!found.rowCount || !runResult.rowCount || !taskResult.rowCount) throw new Error('Model-cost reservation not found.');
    const generation = {
      ...found.rows[0],
      issue_number: runResult.rows[0].issue_number,
      child_key: taskResult.rows[0].child_key
    };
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
    const reserved = Number(generation.reserved_inr);
    await client.query(`
      UPDATE studio_private.build_generations SET status='settled', generation_id=$2, actual_inr=$3, tax_inr=$4,
        provider=COALESCE($5,provider), prompt_tokens=$6, completion_tokens=$7, settled_at=now(),
        metadata=metadata || $8::jsonb
      WHERE request_id=$1
    `, [requestId, generationId, round(actual), round(tax), input.provider || null, Number(input.prompt_tokens) || null, Number(input.completion_tokens) || null,
      JSON.stringify({ reservation_overrun: actual > reserved + 0.00000001, ...(input.provider_rejection ? { provider_rejection: input.provider_rejection, rejected_before_generation: true } : {}) })]);
    await client.query(`
      UPDATE studio_private.build_tasks
      SET reserved_inr=GREATEST(0,reserved_inr-$2), spent_inr=spent_inr+$3, updated_at=now()
      WHERE id=$1
    `, [generation.task_id, reserved, round(actual)]);
    await client.query(`
      UPDATE studio_private.build_runs
      SET master_reserved_inr=GREATEST(0,master_reserved_inr-$2),
          master_spent_inr=master_spent_inr+$3, updated_at=now()
      WHERE id=$1
    `, [generation.build_run_id, reserved, round(actual)]);
    const state = await snapshotRows(client, generation.issue_number, generation.child_key);
    const masterCap = Math.min(Number(state.run.master_cap_inr), BUILD_BUDGETS.master_hard_cap);
    const childCap = Math.min(Number(state.task.child_cap_inr), BUILD_BUDGETS.child_hard_cap);
    const runUsed = Number(state.run.master_spent_inr) + Number(state.run.master_reserved_inr);
    const taskUsed = Number(state.task.spent_inr) + Number(state.task.reserved_inr);
    const runStatus = runUsed >= masterCap ? 'over_budget'
      : runUsed >= masterCap * 0.85 ? 'approval_required'
      : runUsed >= masterCap * 0.70 ? 'warning' : 'active';
    const taskStatus = taskUsed >= childCap ? 'over_budget'
      : taskUsed >= childCap * 0.85 ? 'approval_required'
      : taskUsed >= childCap * 0.70 ? 'warning' : 'active';
    await client.query(`
      UPDATE studio_private.build_runs
      SET status=CASE WHEN status IN ('failed','completed','blocked_usage_unknown','over_budget','approval_required') THEN status ELSE $2 END,
          updated_at=now()
      WHERE id=$1
    `, [generation.build_run_id, runStatus]);
    await client.query(`
      UPDATE studio_private.build_tasks
      SET status=CASE WHEN status IN ('failed','completed','blocked_usage_unknown','over_budget','approval_required') THEN status ELSE $2 END,
          updated_at=now()
      WHERE id=$1
    `, [generation.task_id, taskStatus]);
    return snapshotRows(client, generation.issue_number, generation.child_key);
  });
}

export async function finalizeBuildSession(input) {
  const sessionId = input?.session_id;
  if (!validUuid(sessionId)) throw new Error('Invalid build gateway session id.');
  const outcome = input.outcome === 'success' ? 'completed' : 'failed';
  return transaction(async client => {
    const identity = await client.query(`
      SELECT build_run_id, task_id FROM studio_private.build_gateway_sessions WHERE id=$1
    `, [sessionId]);
    if (!identity.rowCount) throw new Error('Build gateway session not found.');
    const runResult = await client.query(`
      SELECT id AS run_id, issue_number FROM studio_private.build_runs WHERE id=$1 FOR UPDATE
    `, [identity.rows[0].build_run_id]);
    const taskResult = await client.query(`
      SELECT id AS task_id, child_key FROM studio_private.build_tasks WHERE id=$1 FOR UPDATE
    `, [identity.rows[0].task_id]);
    const found = await client.query(`
      SELECT id FROM studio_private.build_gateway_sessions WHERE id=$1 FOR UPDATE
    `, [sessionId]);
    if (!found.rowCount || !runResult.rowCount || !taskResult.rowCount) throw new Error('Build gateway session not found.');
    const session = { ...found.rows[0], ...runResult.rows[0], ...taskResult.rows[0] };
    await client.query(`
      UPDATE studio_private.build_gateway_sessions SET status=$2, finished_at=now()
      WHERE id=$1 AND status='active'
    `, [sessionId, outcome]);
    const active = await client.query(`
      SELECT count(*)::int AS n FROM studio_private.build_gateway_sessions
      WHERE build_run_id=$1 AND status='active' AND expires_at>now()
    `, [session.run_id]);
    if (!active.rows[0].n) {
      const state = await snapshotRows(client, session.issue_number, session.child_key);
      if (!['blocked_usage_unknown','over_budget','approval_required'].includes(state.run.status)) {
        await client.query('UPDATE studio_private.build_runs SET status=$2, updated_at=now() WHERE id=$1', [session.run_id, outcome]);
      }
      if (!['blocked_usage_unknown','over_budget','approval_required'].includes(state.task.status)) {
        await client.query('UPDATE studio_private.build_tasks SET status=$2, updated_at=now() WHERE id=$1', [session.task_id, outcome]);
      }
    }
    return await snapshotRows(client, session.issue_number, session.child_key);
  });
}

const scopeUnder = (a, b) => a === b || b.startsWith(a + '/');
function scopesOverlap(a, b) {
  if (a.database_scope && b.database_scope) return true;
  if (!a.files.length || !b.files.length || a.files.includes('**') || b.files.includes('**')) return true;
  return a.files.some(x => b.files.some(y => scopeUnder(x, y) || scopeUnder(y, x)));
}

// Database transaction + advisory lock makes cross-master scope claims atomic.
export async function claimBuildScope({ master_issue_number, files = [], database_scope = false }) {
  const master = Number(master_issue_number);
  const normalized = [...new Set((Array.isArray(files) ? files : [])
    .map(value => String(value || '').trim().replace(/^\/|\/$/g, ''))
    .filter(Boolean))].sort();
  if (!validIssue(master) || (!normalized.length && !database_scope)
    || normalized.some(path => path.startsWith('../') || path.split('/').includes('..'))) {
    throw new Error('A master build needs a valid issue number and explicit file/database scope.');
  }
  return transaction(async client => {
    await client.query("SELECT pg_advisory_xact_lock(hashtext('airline-studio-build-scope-claims'))");
    const own = await client.query(
      "SELECT master_issue_number FROM studio_private.build_scope_claims WHERE master_issue_number=$1 AND status='active' FOR UPDATE",
      [master]
    );
    if (own.rowCount) throw new Error('This master build already holds an active scope claim.');
    const rows = await client.query(
      "SELECT master_issue_number, files, database_scope FROM studio_private.build_scope_claims WHERE status='active' AND master_issue_number<>$1 ORDER BY claimed_at FOR UPDATE",
      [master]
    );
    const conflict = rows.rows.find(row => scopesOverlap(
      { files: normalized, database_scope: !!database_scope },
      { files: row.files || [], database_scope: !!row.database_scope }
    ));
    if (conflict) throw new Error('Build blocked: file/database scope overlaps active Master Issue #' + conflict.master_issue_number + '.');
    await client.query(
      "INSERT INTO studio_private.build_scope_claims (master_issue_number, files, database_scope, status, claimed_at, released_at) VALUES ($1,$2,$3,'active',now(),NULL) ON CONFLICT (master_issue_number) DO UPDATE SET files=EXCLUDED.files, database_scope=EXCLUDED.database_scope, status='active', claimed_at=now(), released_at=NULL",
      [master, normalized, !!database_scope]
    );
    return { claimed: true, master_issue_number: master, files: normalized, database_scope: !!database_scope };
  });
}

export async function updateBuildScope({ master_issue_number, files = [], database_scope = false }) {
  const master = Number(master_issue_number);
  const normalized = [...new Set((Array.isArray(files) ? files : [])
    .map(value => String(value || '').trim().replace(/^\/|\/$/g, ''))
    .filter(Boolean))].sort();
  if (!validIssue(master) || (!normalized.length && !database_scope)
    || normalized.some(path => path.startsWith('../') || path.split('/').includes('..'))) {
    throw new Error('A master build needs a valid issue number and explicit file/database scope.');
  }
  return transaction(async client => {
    await client.query("SELECT pg_advisory_xact_lock(hashtext('airline-studio-build-scope-claims'))");
    const rows = await client.query(
      "SELECT master_issue_number, files, database_scope FROM studio_private.build_scope_claims WHERE status='active' AND master_issue_number<>$1 ORDER BY claimed_at FOR UPDATE",
      [master]
    );
    const conflict = rows.rows.find(row => scopesOverlap(
      { files: normalized, database_scope: !!database_scope },
      { files: row.files || [], database_scope: !!row.database_scope }
    ));
    if (conflict) throw new Error('Updated child scope conflicts with active Master Issue #' + conflict.master_issue_number + '.');
    await client.query(
      "INSERT INTO studio_private.build_scope_claims (master_issue_number, files, database_scope, status, claimed_at, released_at) VALUES ($1,$2,$3,'active',now(),NULL) ON CONFLICT (master_issue_number) DO UPDATE SET files=EXCLUDED.files, database_scope=EXCLUDED.database_scope, status='active', claimed_at=now(), released_at=NULL",
      [master, normalized, !!database_scope]
    );
    return { claimed: true, master_issue_number: master, files: normalized, database_scope: !!database_scope };
  });
}

export async function releaseBuildScope(masterIssueNumber, status = 'completed') {
  const master = Number(masterIssueNumber);
  if (!validIssue(master) || !['completed', 'released'].includes(status)) throw new Error('Invalid build scope release.');
  return transaction(async client => {
    await client.query(
      "UPDATE studio_private.build_scope_claims SET status=$2, released_at=now() WHERE master_issue_number=$1 AND status='active'",
      [master, status]
    );
    return true;
  });
}
export async function listActiveBuildScopes() {
  return transaction(async client => {
    const result = await client.query(
      "SELECT master_issue_number, files, database_scope, claimed_at FROM studio_private.build_scope_claims WHERE status='active' ORDER BY claimed_at"
    );
    return result.rows;
  });
}
