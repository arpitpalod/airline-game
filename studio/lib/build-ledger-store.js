import pg from 'pg';
import { createCipheriv, createDecipheriv, createHash, randomBytes, randomUUID } from 'node:crypto';
import { isTemporaryBuildTrial } from './build-governance.js';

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
function encryptionKey() {
  const secret = process.env.STUDIO_BUILD_SIGNING_KEY;
  if (!secret) throw new Error('STUDIO_BUILD_SIGNING_KEY is required to encrypt build provider credentials.');
  return createHash('sha256').update('airline-studio-build-provider-key-v1:').update(secret).digest();
}
export function encryptProviderKey(value) {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', encryptionKey(), iv);
  const ciphertext = Buffer.concat([cipher.update(value, 'utf8'), cipher.final()]);
  return { ciphertext: ciphertext.toString('base64'), iv: iv.toString('base64'), tag: cipher.getAuthTag().toString('base64') };
}
export function decryptProviderKey(value) {
  if (!value.provider_key_ciphertext || !value.provider_key_iv || !value.provider_key_tag) return null;
  const decipher = createDecipheriv('aes-256-gcm', encryptionKey(), Buffer.from(value.provider_key_iv, 'base64'));
  decipher.setAuthTag(Buffer.from(value.provider_key_tag, 'base64'));
  return Buffer.concat([
    decipher.update(Buffer.from(value.provider_key_ciphertext, 'base64')),
    decipher.final()
  ]).toString('utf8');
}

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


export async function getBuildLedgerOverview(issueNumber) {
  if (!validIssue(issueNumber)) throw new Error('Invalid build ledger identity.');
  return transaction(async client => {
    const runResult = await client.query(
      "SELECT id, issue_number, master_cap_usd::float8, master_spent_usd::float8, master_reserved_usd::float8, status, created_at, updated_at FROM studio_private.build_runs WHERE issue_number=$1 AND owner_key=$2",
      [issueNumber, OWNER]
    );
    if (!runResult.rowCount) return { run: null, tasks: [] };
    const tasks = await client.query(
      "SELECT child_key, child_cap_usd::float8, spent_usd::float8, reserved_usd::float8, status, created_at, updated_at FROM studio_private.build_tasks WHERE build_run_id=$1 ORDER BY created_at",
      [runResult.rows[0].id]
    );
    return { run: runResult.rows[0], tasks: tasks.rows };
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
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    await client.query(`
      UPDATE studio_private.build_gateway_sessions SET status='expired', finished_at=now()
      WHERE build_run_id=$1 AND status='active' AND expires_at <= now()
    `, [run.id]);
    const trialMode = isTemporaryBuildTrial(issueNumber);
    const blockedStates = trialMode ? ['blocked_usage_unknown','over_budget'] : ['blocked_usage_unknown','over_budget','approval_required'];
    if (blockedStates.includes(run.status) || blockedStates.includes(task.status)) {
      throw new Error('Build budget is blocked (' + run.status + '/' + task.status + '). Owner approval or usage reconciliation is required.');
    }
    if (trialMode && (Number(run.master_spent_usd) >= Number(run.master_cap_usd) - 1e-8
      || Number(task.spent_usd) >= Number(task.child_cap_usd) - 1e-8)) {
      throw new Error('Temporary trial reached its provider-backed hard budget; no further model request is authorised.');
    }
    const hash = tokenHash(token);
    const sessionId = randomUUID();
    const expires = new Date(Date.now() + 2 * 60 * 60 * 1000);
    await client.query(`
      INSERT INTO studio_private.build_gateway_sessions
        (id, build_run_id, task_id, token_hash, model, workflow_run_id, run_attempt, expires_at)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
    `, [sessionId, run.id, task.id, hash, input.model, runId, attempt, expires]);
    const runUsed = Number(run.master_spent_usd) + Number(run.master_reserved_usd);
    const taskUsed = Number(task.spent_usd) + Number(task.reserved_usd);
    const runStartStatus = trialMode ? (runUsed >= Number(run.master_cap_usd) * 0.70 ? 'warning' : 'active') : (runUsed >= Number(run.master_cap_usd) * 0.85 ? 'approval_required' : runUsed >= Number(run.master_cap_usd) * 0.70 ? 'warning' : 'active');
    const taskStartStatus = trialMode ? (taskUsed >= Number(task.child_cap_usd) * 0.70 ? 'warning' : 'active') : (taskUsed >= Number(task.child_cap_usd) * 0.85 ? 'approval_required' : taskUsed >= Number(task.child_cap_usd) * 0.70 ? 'warning' : 'active');
    await client.query('UPDATE studio_private.build_runs SET status=$2, updated_at=now() WHERE id=$1', [run.id, runStartStatus]);
    await client.query('UPDATE studio_private.build_tasks SET status=$2, updated_at=now() WHERE id=$1', [task.id, taskStartStatus]);
    return { session_id: sessionId, expires_at: expires.toISOString(), ...(await snapshotRows(client, issueNumber, childKey)) };
  });
}

export async function attachBuildProviderKey(sessionId, providerKey, providerKeyHash) {
  if (!validUuid(sessionId) || typeof providerKey !== 'string' || !providerKey
    || typeof providerKeyHash !== 'string' || !providerKeyHash) throw new Error('Invalid temporary provider credential.');
  const encrypted = encryptProviderKey(providerKey);
  return transaction(async client => {
    const result = await client.query(`
      UPDATE studio_private.build_gateway_sessions
      SET provider_key_hash=$2, provider_key_ciphertext=$3, provider_key_iv=$4, provider_key_tag=$5
      WHERE id=$1 AND status='active' AND expires_at>now()
      RETURNING id
    `, [sessionId, providerKeyHash, encrypted.ciphertext, encrypted.iv, encrypted.tag]);
    if (!result.rowCount) throw new Error('Build session expired before provider key could be attached.');
    return true;
  });
}

export async function getBuildSessionByToken(token) {
  if (typeof token !== 'string' || !/^[a-f0-9]{64}$/i.test(token)) return null;
  const hash = tokenHash(token);
  return transaction(async client => {
    const found = await client.query(`
      SELECT s.id AS session_id, s.model, s.provider_key_hash, s.provider_key_ciphertext, s.provider_key_iv, s.provider_key_tag, s.workflow_run_id, s.run_attempt, s.expires_at,
        r.issue_number, r.id AS build_run_id, r.master_cap_usd::float8,
        r.master_spent_usd::float8, r.master_reserved_usd::float8, r.status AS run_status,
        t.id AS task_id, t.child_key, t.child_cap_usd::float8,
        t.spent_usd::float8, t.reserved_usd::float8, t.status AS task_status
      FROM studio_private.build_gateway_sessions s
      JOIN studio_private.build_runs r ON r.id=s.build_run_id
      JOIN studio_private.build_tasks t ON t.id=s.task_id
      WHERE s.token_hash=$1 AND s.status='active' AND s.expires_at > now()
      LIMIT 1
    `, [hash]);
    if (!found.rowCount) return null;
    const row = found.rows[0];
    const providerApiKey = decryptProviderKey(row);
    if (!providerApiKey) return null;
    return { ...row, provider_api_key: providerApiKey };
  });
}

export async function reserveBuildSpend(input) {
  const issueNumber = Number(input?.issue_number);
  const childKey = input?.child_key || 'execution';
  const requestId = input?.request_id;
  const requestHash = input?.request_hash;
  const sessionId = input?.session_id;
  const amount = Number(input?.reserved_usd);
  const model = String(input?.model || '').slice(0, 200);
  if (!validIssue(issueNumber) || !validChild(childKey) || !validUuid(requestId) || !validUuid(sessionId)
    || typeof requestHash !== 'string' || !/^[a-f0-9]{64}$/i.test(requestHash)
    || !Number.isFinite(amount) || amount < 0 || amount > 0.50 || !model) throw new Error('Invalid model-cost reservation.');
  return transaction(async client => {
    const run = await ensureRun(client, issueNumber);
    const task = await ensureTask(client, run.id, childKey);
    const session = await client.query(`
      SELECT id, model, workflow_run_id, run_attempt FROM studio_private.build_gateway_sessions
      WHERE id=$1 AND build_run_id=$2 AND task_id=$3 AND status='active' AND expires_at>now()
      FOR UPDATE
    `, [sessionId, run.id, task.id]);
    if (!session.rowCount) throw new Error('Build gateway session has expired or been revoked.');
    if (session.rows[0].model !== model) throw new Error('This session is authorised for model ' + session.rows[0].model + ' only.');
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
    const trialMode = isTemporaryBuildTrial(issueNumber);
    const blockedStates = trialMode ? ['blocked_usage_unknown','over_budget'] : ['blocked_usage_unknown','over_budget','approval_required'];
    if (blockedStates.includes(run.status) || blockedStates.includes(task.status)) {
      throw new Error('Build budget is blocked (' + run.status + '/' + task.status + '). Owner approval or usage reconciliation is required.');
    }
    const masterUsed = Number(run.master_spent_usd) + Number(run.master_reserved_usd);
    const childUsed = Number(task.spent_usd) + Number(task.reserved_usd);
    if (trialMode) {
      if (masterUsed + amount >= Number(run.master_cap_usd) - 1e-8
        || childUsed + amount >= Number(task.child_cap_usd) - 1e-8) {
        throw new Error('Temporary trial reached its provider-backed hard budget; no further model request is authorised.');
      }
    } else if (masterUsed >= Number(run.master_cap_usd) * 0.85 - 1e-8
      || childUsed >= Number(task.child_cap_usd) * 0.85 - 1e-8
      || masterUsed + amount > Number(run.master_cap_usd) * 0.85 + 1e-8
      || childUsed + amount > Number(task.child_cap_usd) * 0.85 + 1e-8) {
      throw new Error('The 85% budget approval threshold has been reached. No model request was authorised.');
    }
    const childProjected = childUsed + amount;
    const masterProjected = masterUsed + amount;
    await client.query('UPDATE studio_private.build_tasks SET reserved_usd=reserved_usd+$2, status=$3, updated_at=now() WHERE id=$1', [task.id, amount, childProjected >= Number(task.child_cap_usd) * 0.70 ? 'warning' : 'active']);
    await client.query('UPDATE studio_private.build_runs SET master_reserved_usd=master_reserved_usd+$2, status=$3, updated_at=now() WHERE id=$1', [run.id, amount, masterProjected >= Number(run.master_cap_usd) * 0.70 ? 'warning' : 'active']);
    await client.query(`
      INSERT INTO studio_private.build_generations
        (build_run_id, task_id, session_id, request_id, request_hash, model, workflow_run_id, run_attempt, reserved_usd, metadata)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb)
    `, [run.id, task.id, sessionId, requestId, requestHash, model, session.rows[0].workflow_run_id,
      session.rows[0].run_attempt, amount, JSON.stringify({ source: 'vercel-openrouter-budget-gateway' })]);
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
    const reserved = Number(generation.reserved_usd);
    await client.query(`
      UPDATE studio_private.build_generations SET status='settled', generation_id=$2, actual_usd=$3,
        prompt_tokens=$4, completion_tokens=$5, settled_at=now(),
        metadata=metadata || $6::jsonb
      WHERE request_id=$1
    `, [requestId, generationId, round(actual), Number(input.prompt_tokens) || null, Number(input.completion_tokens) || null,
      JSON.stringify({ reservation_overrun: actual > reserved + 0.00000001, ...(input.provider_rejection ? { provider_rejection: input.provider_rejection, rejected_before_generation: true } : {}) })]);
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
    const trialMode = isTemporaryBuildTrial(generation.issue_number);
    const runStatus = runUsed >= Number(state.run.master_cap_usd) ? 'over_budget'
      : !trialMode && runUsed >= Number(state.run.master_cap_usd) * 0.85 ? 'approval_required'
      : runUsed >= Number(state.run.master_cap_usd) * 0.70 ? 'warning' : 'active';
    const taskStatus = taskUsed >= Number(state.task.child_cap_usd) ? 'over_budget'
      : !trialMode && taskUsed >= Number(state.task.child_cap_usd) * 0.85 ? 'approval_required'
      : taskUsed >= Number(state.task.child_cap_usd) * 0.70 ? 'warning' : 'active';
    await client.query(`
      UPDATE studio_private.build_runs
      SET status=CASE WHEN status IN ('failed','completed','blocked_usage_unknown','over_budget') OR (status='approval_required' AND $3::boolean=false) THEN status ELSE $2 END,
          updated_at=now()
      WHERE id=$1
    `, [generation.build_run_id, runStatus, trialMode]);
    await client.query(`
      UPDATE studio_private.build_tasks
      SET status=CASE WHEN status IN ('failed','completed','blocked_usage_unknown','over_budget') OR (status='approval_required' AND $3::boolean=false) THEN status ELSE $2 END,
          updated_at=now()
      WHERE id=$1
    `, [generation.task_id, taskStatus, trialMode]);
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
      SELECT id, provider_key_hash FROM studio_private.build_gateway_sessions WHERE id=$1 FOR UPDATE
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
    return { ...(await snapshotRows(client, session.issue_number, session.child_key)), provider_key_hash: session.provider_key_hash };
  });
}

export async function clearBuildProviderKey(sessionId) {
  if (!validUuid(sessionId)) throw new Error('Invalid build gateway session id.');
  return transaction(async client => {
    await client.query(`
      UPDATE studio_private.build_gateway_sessions
      SET provider_key_hash=NULL, provider_key_ciphertext=NULL, provider_key_iv=NULL, provider_key_tag=NULL
      WHERE id=$1
    `, [sessionId]);
    return true;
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
