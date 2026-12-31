import pg from 'pg';
import { randomUUID } from 'node:crypto';
import { makeTitle, normaliseMessages, validConversationId } from './history-validation.js';
import { tidy } from './cards.js';
import { validateOrchestrationState } from './orchestration-contract.js';
import { draftKnowledgeFromTask } from './investigation-tasks.js';

const { Pool } = pg;
const OWNER = 'studio-owner';
let pool;

function dbPool() {
  // Studio's own write login. It lives only in Vercel, so the builder never holds it.
  const url = process.env.STUDIO_WRITER_URL;
  if (!url) throw new Error('Conversation history is unavailable because STUDIO_WRITER_URL is not configured.');
  if (!pool) {
    pool = new Pool({
      connectionString: url,
      ssl: { rejectUnauthorized: false },
      max: 2,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 8_000,
      statement_timeout: 8_000,
      query_timeout: 10_000,
      application_name: 'airline-studio-history'
    });
    pool.on('error', () => {});
  }
  return pool;
}

async function withHistory(run) {
  const client = await dbPool().connect();
  let open = false;
  try {
    await client.query('BEGIN');
    open = true;
    // The login role has no application-table grants of its own. It can assume
    // only this dedicated, non-login role for the duration of this transaction.
    await client.query('SET LOCAL ROLE studio_history_access');
    const result = await run(client);
    await client.query('COMMIT');
    open = false;
    return result;
  } catch (error) {
    if (open) try { await client.query('ROLLBACK'); } catch {}
    throw error;
  } finally {
    client.release();
  }
}

export async function listConversations(search = '', archived = false) {
  const q = String(search || '').trim().slice(0, 120);
  return withHistory(async client => {
    const result = await client.query(`
      SELECT c.id, c.title, c.model, c.created_at, c.updated_at,
        (SELECT count(*)::int FROM studio_private.messages m WHERE m.conversation_id = c.id) AS message_count
      FROM studio_private.conversations c
      WHERE c.owner_key = $1
        AND (($2 = false AND c.archived_at IS NULL) OR ($2 = true AND c.archived_at IS NOT NULL))
        AND ($3 = '' OR c.title ILIKE '%' || $3 || '%'
          OR EXISTS (SELECT 1 FROM studio_private.messages m
            WHERE m.conversation_id = c.id AND m.content ILIKE '%' || $3 || '%'))
      ORDER BY c.updated_at DESC
      LIMIT 100
    `, [OWNER, archived === true, q]);
    return result.rows;
  });
}

export async function createConversation({ title, model }) {
  return withHistory(async client => {
    const result = await client.query(`
      INSERT INTO studio_private.conversations (owner_key, title, model)
      VALUES ($1, $2, $3)
      RETURNING id, title, model, created_at, updated_at
    `, [OWNER, makeTitle(title), typeof model === 'string' ? model.slice(0, 200) : null]);
    return result.rows[0];
  });
}

export async function getConversation(id) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  return withHistory(async client => {
    const found = await client.query(`
      SELECT id, title, model, created_at, updated_at
      FROM studio_private.conversations
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NULL
    `, [id, OWNER]);
    if (!found.rowCount) return null;
    const messages = await client.query(`
      SELECT id, role, content, model, cost::float8 AS cost, created_at
      FROM studio_private.messages
      WHERE conversation_id = $1
      ORDER BY seq DESC
      LIMIT 1000
    `, [id]);
    const drafts = await client.query(`
      SELECT id, source_message_id, payload, status, github_issue_number, created_at
      FROM studio_private.build_drafts
      WHERE conversation_id = $1 AND status <> 'added'
      ORDER BY created_at
    `, [id]);
    const chatRequests = await client.query(`
      SELECT r.request_id, r.status, r.created_at, r.orchestration_state
      FROM studio_private.chat_requests r
      JOIN studio_private.messages u
        ON u.id = r.request_id AND u.conversation_id = r.conversation_id AND u.role = 'user'
      WHERE r.conversation_id = $1
        AND NOT EXISTS (
          SELECT 1 FROM studio_private.messages a
          WHERE a.conversation_id = r.conversation_id AND a.role = 'assistant'
            AND a.seq > u.seq
            AND a.seq < COALESCE((
              SELECT min(next_user.seq) FROM studio_private.messages next_user
              WHERE next_user.conversation_id = r.conversation_id
                AND next_user.role = 'user' AND next_user.seq > u.seq
            ), 9223372036854775807::bigint)
        )
      ORDER BY r.created_at DESC
      LIMIT 20
    `, [id]);
    return {
      ...found.rows[0],
      messages: messages.rows.reverse(),
      drafts: drafts.rows.map(d => ({ ...d.payload, draftId: d.id, sourceMessageId: d.source_message_id, status: d.status })),
      chatRequests: chatRequests.rows
    };
  });
}

export async function appendMessages(id, input, draftInput = []) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  const messages = normaliseMessages(input);
  if (!Array.isArray(draftInput) || draftInput.length > 8) throw new Error('Invalid build draft list.');
  const drafts = draftInput.map(d => ({ id: validConversationId(d?.draftId) ? d.draftId : randomUUID(), payload: tidy(d) }));
  const sourceMessage = [...messages].reverse().find(m => m.role === 'assistant');
  if (drafts.length && !sourceMessage) throw new Error('Build drafts must be attached to an assistant message.');
  return withHistory(async client => {
    const exists = await client.query(`
      SELECT id FROM studio_private.conversations
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NULL
      FOR UPDATE
    `, [id, OWNER]);
    if (!exists.rowCount) throw new Error('Conversation not found. Refresh History.');
    let inserted = 0;
    for (const m of messages) {
      const result = await client.query(`
        INSERT INTO studio_private.messages (id, conversation_id, role, content, model, cost)
        VALUES ($1, $2, $3, $4, $5, $6)
        ON CONFLICT (id) DO NOTHING
      `, [m.id, id, m.role, m.content, m.model, m.cost]);
      inserted += result.rowCount;
    }
    for (const draft of drafts) {
      await client.query(`
        INSERT INTO studio_private.build_drafts (id, conversation_id, source_message_id, payload)
        VALUES ($1, $2, $3, $4::jsonb)
        ON CONFLICT (id) DO NOTHING
      `, [draft.id, id, sourceMessage.id, JSON.stringify(draft.payload)]);
    }
    const lastModel = [...messages].reverse().find(m => m.model)?.model;
    await client.query(`
      UPDATE studio_private.conversations
      SET updated_at = now(), model = COALESCE($3, model)
      WHERE id = $1 AND owner_key = $2
    `, [id, OWNER, lastModel || null]);
    return { inserted };
  });
}

export async function renameConversation(id, title) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  return withHistory(async client => {
    const result = await client.query(`
      UPDATE studio_private.conversations
      SET title = $3, updated_at = now()
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NULL
      RETURNING id, title, model, updated_at
    `, [id, OWNER, makeTitle(title)]);
    return result.rows[0] || null;
  });
}

export async function archiveConversation(id) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  return withHistory(async client => {
    const result = await client.query(`
      UPDATE studio_private.conversations
      SET archived_at = now(), updated_at = now()
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NULL
      RETURNING id
    `, [id, OWNER]);
    return !!result.rowCount;
  });
}

export async function unarchiveConversation(id) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  return withHistory(async client => {
    const result = await client.query(`
      UPDATE studio_private.conversations
      SET archived_at = NULL, updated_at = now()
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NOT NULL
      RETURNING id
    `, [id, OWNER]);
    return !!result.rowCount;
  });
}

export async function claimBuildDraft(id) {
  if (!validConversationId(id)) throw new Error('Invalid build draft id.');
  return withHistory(async client => {
    const result = await client.query(`
      SELECT id, conversation_id, payload, status, github_issue_number, attempted_at
      FROM studio_private.build_drafts WHERE id = $1 FOR UPDATE
    `, [id]);
    if (!result.rowCount) throw new Error('Build draft not found.');
    const draft = result.rows[0];
    if (draft.status === 'added') return { ...draft, alreadyAdded: true };
    if (draft.status === 'adding') return { ...draft, inProgress: true };
    await client.query(`UPDATE studio_private.build_drafts SET status = 'adding', attempted_at = now() WHERE id = $1`, [id]);
    return draft;
  });
}
export async function finishBuildDraft(id, issueNumber) {
  if (!validConversationId(id) || !Number.isSafeInteger(issueNumber) || issueNumber < 1) throw new Error('Invalid build draft completion.');
  return withHistory(async client => {
    const result = await client.query(`
      UPDATE studio_private.build_drafts
      SET status = 'added', github_issue_number = $2, added_at = now()
      WHERE id = $1 AND status <> 'added'
      RETURNING id
    `, [id, issueNumber]);
    return !!result.rowCount;
  });
}
export async function releaseBuildDraft(id) {
  if (!validConversationId(id)) return;
  return withHistory(async client => {
    await client.query(`UPDATE studio_private.build_drafts SET status = 'draft' WHERE id = $1 AND status = 'adding'`, [id]);
  });
}

const CHAT_REQUEST_STALE_MS = 10 * 60_000;

/**
 * Atomically claim a chat request before any model inference.
 * Replays are safe: completed responses are returned, active requests remain
 * pending, and abandoned requests become uncertain rather than being rerun.
 */
export async function claimStudioChatRequest(requestId, conversationId) {
  if (!validConversationId(requestId) || !validConversationId(conversationId)) {
    throw new Error('Invalid Studio Chat request or conversation id.');
  }
  return withHistory(async client => {
    const conversation = await client.query(`
      SELECT id FROM studio_private.conversations
      WHERE id = $1 AND owner_key = $2 AND archived_at IS NULL
      FOR SHARE
    `, [conversationId, OWNER]);
    if (!conversation.rowCount) throw new Error('Conversation not found. Refresh History.');
    const sourceMessage = await client.query(`
      SELECT id FROM studio_private.messages
      WHERE id = $1 AND conversation_id = $2 AND role = 'user'
    `, [requestId, conversationId]);
    if (!sourceMessage.rowCount) throw new Error('A Chat request must reference its already-saved user message.');

    const inserted = await client.query(`
      INSERT INTO studio_private.chat_requests (request_id, conversation_id)
      VALUES ($1, $2)
      ON CONFLICT (request_id) DO NOTHING
      RETURNING request_id
    `, [requestId, conversationId]);

    const result = await client.query(`
      SELECT request_id, conversation_id, status, response, created_at
      FROM studio_private.chat_requests
      WHERE request_id = $1
      FOR UPDATE
    `, [requestId]);
    const request = result.rows[0];
    if (!request || request.conversation_id !== conversationId) {
      throw new Error('This request id is already associated with another conversation.');
    }
    if (inserted.rowCount) return { status: 'claimed' };
    if (request.status === 'completed') return { status: 'completed', response: request.response };
    if (request.status === 'uncertain') return { status: 'uncertain' };

    if (Date.now() - new Date(request.created_at).getTime() > CHAT_REQUEST_STALE_MS) {
      await client.query(`
        UPDATE studio_private.chat_requests
        SET status = 'uncertain', updated_at = now()
        WHERE request_id = $1 AND status = 'processing'
      `, [requestId]);
      return { status: 'uncertain' };
    }
    return { status: 'processing' };
  });
}

export async function completeStudioChatRequest(requestId, conversationId, response) {
  if (!validConversationId(requestId) || !validConversationId(conversationId)
    || !response || !['complete', 'failure'].includes(response.event)
    || !response.data || typeof response.data !== 'object' || Array.isArray(response.data)) {
    throw new Error('Invalid Studio Chat completion payload.');
  }
  const serialised = JSON.stringify(response);
  if (serialised.length > 150_000) throw new Error('Studio Chat response is too large to persist safely.');
  return withHistory(async client => {
    const result = await client.query(`
      UPDATE studio_private.chat_requests
      SET status = 'completed', response = $3::jsonb, updated_at = now(), completed_at = now()
      WHERE request_id = $1 AND conversation_id = $2 AND status = 'processing'
      RETURNING request_id
    `, [requestId, conversationId, serialised]);
    if (result.rowCount) return true;

    const existing = await client.query(`
      SELECT status FROM studio_private.chat_requests
      WHERE request_id = $1 AND conversation_id = $2
    `, [requestId, conversationId]);
    if (existing.rows[0]?.status === 'completed') return true;
    throw new Error('Studio Chat request could not be marked complete; its inference will not be repeated automatically.');
  });
}



/**
 * Persist each validated orchestration transition while the request is active.
 * The row lock and monotonic sequence prevent stale/out-of-order writers from
 * overwriting a newer checkpoint. This never reclaims or replays inference.
 */
export async function persistStudioChatOrchestration(requestId, conversationId, state) {
  if (!validConversationId(requestId) || !validConversationId(conversationId)
    || !validateOrchestrationState(state)
    || state.request_id !== requestId || state.conversation_id !== conversationId) {
    throw new Error('Invalid Studio Chat orchestration checkpoint.');
  }
  const serialised = JSON.stringify(state);
  if (serialised.length > 100_000) throw new Error('Studio Chat orchestration history exceeds its persistence limit.');
  return withHistory(async client => {
    const current = await client.query(`
      SELECT status, orchestration_state
      FROM studio_private.chat_requests
      WHERE request_id = $1 AND conversation_id = $2
      FOR UPDATE
    `, [requestId, conversationId]);
    if (!current.rowCount || current.rows[0].status !== 'processing') {
      throw new Error('Studio Chat orchestration checkpoint is no longer writable.');
    }
    const previousSequence = Number(current.rows[0].orchestration_state?.sequence || 0);
    if (state.sequence !== previousSequence + 1) {
      throw new Error('Studio Chat orchestration sequence conflict; refusing to overwrite a newer checkpoint.');
    }
    await client.query(`
      UPDATE studio_private.chat_requests
      SET orchestration_state = $3::jsonb, updated_at = now()
      WHERE request_id = $1 AND conversation_id = $2 AND status = 'processing'
    `, [requestId, conversationId, serialised]);
    return { sequence: state.sequence };
  });
}

/** Prior task notes are leads, not authoritative evidence. Never expose raw chat messages. */
export async function findPriorInvestigationTasks({capability, question, requestId}) {
  const terms = String(question || '').toLowerCase().match(/[a-z0-9_]{4,}/g) || [];
  const stop = new Set(['with','that','this','from','what','where','which','find','inspect','identify','their','have','into','only','should','need','then']);
  const keywords = [...new Set(terms.filter(t => !stop.has(t)))].slice(0, 8);
  if (!keywords.length) return [];
  return withHistory(async client => {
    const result = await client.query(`
      SELECT r.request_id, r.orchestration_state
      FROM studio_private.chat_requests r
      JOIN studio_private.conversations c ON c.id = r.conversation_id
      WHERE c.owner_key = $1 AND c.archived_at IS NULL AND r.request_id <> $2
        AND r.status = 'completed' AND r.orchestration_state ? 'investigation_tasks'
      ORDER BY r.updated_at DESC LIMIT 40
    `, [OWNER, requestId]);
    const matches = [];
    for (const row of result.rows) for (const task of row.orchestration_state?.investigation_tasks || []) {
      if (!['completed','partial'].includes(task.status)) continue;
      const derivedDrafts = draftKnowledgeFromTask(task);
      const registry = row.orchestration_state?.knowledge_entries || [];
      const relatedEntries = registry.filter(entry => (entry.task_ids || []).includes(task.task_id));
      const knowledge_drafts = derivedDrafts.map(draft =>
        relatedEntries.find(entry => entry.entry_id === draft.entry_id || entry.knowledge_key === draft.knowledge_key) || draft);
      const taskText = [task.question, task.summary, ...(task.findings || []).flatMap(finding => [finding.claim, finding.source])].join(' ');
      const knowledgeText = knowledge_drafts.flatMap(entry =>
        [entry.title, entry.body, ...(entry.source_refs || [])]).join(' ');
      const taskScore = keywords.filter(k => taskText.toLowerCase().includes(k)).length;
      const knowledgeScore = keywords.filter(k => knowledgeText.toLowerCase().includes(k)).length;
      const score = Math.max(taskScore, knowledgeScore);
      if (score) matches.push({request_id:row.request_id, task_id:task.task_id, question:task.question,
        summary:task.summary, capability:task.capability, findings:task.findings, knowledge_drafts,
        score, prior_status:task.status, status:'historical_unverified'});
    }
    return matches.sort((a,b)=>b.score-a.score).slice(0, 6);
  });
}
