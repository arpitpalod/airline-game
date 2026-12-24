import pg from 'pg';
import { randomUUID } from 'node:crypto';

const { Pool } = pg;
const OWNER = 'studio-owner';
let pool;

function dbPool() {
  const url = process.env.STUDIO_HISTORY_DATABASE_URL;
  if (!url) throw new Error('Conversation history is not configured yet. Add STUDIO_HISTORY_DATABASE_URL to Vercel Production.');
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

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const validConversationId = value => typeof value === 'string' && UUID.test(value);
export function makeTitle(value) {
  const title = String(value || '').replace(/\s+/g, ' ').trim().slice(0, 80);
  return title || 'New chat';
}
export function normaliseMessages(input) {
  if (!Array.isArray(input) || input.length < 1 || input.length > 50) throw new Error('Send between 1 and 50 messages at a time.');
  return input.map(m => {
    if (!m || !['user', 'assistant'].includes(m.role) || typeof m.content !== 'string' || !m.content.trim() || m.content.length > 50000)
      throw new Error('A message is invalid or too long.');
    const id = m.id && UUID.test(m.id) ? m.id : randomUUID();
    const cost = Number(m.cost || 0);
    if (!Number.isFinite(cost) || cost < 0 || cost > 1000) throw new Error('Invalid message cost.');
    return {
      id, role: m.role, content: m.content, model: typeof m.model === 'string' ? m.model.slice(0, 200) : null,
      cost
    };
  });
}

export async function listConversations(search = '') {
  const q = String(search || '').trim().slice(0, 120);
  return withHistory(async client => {
    const result = await client.query(`
      SELECT c.id, c.title, c.model, c.created_at, c.updated_at,
        (SELECT count(*)::int FROM studio_private.messages m WHERE m.conversation_id = c.id) AS message_count
      FROM studio_private.conversations c
      WHERE c.owner_key = $1 AND c.archived_at IS NULL
        AND ($2 = '' OR c.title ILIKE '%' || $2 || '%'
          OR EXISTS (SELECT 1 FROM studio_private.messages m
            WHERE m.conversation_id = c.id AND m.content ILIKE '%' || $2 || '%'))
      ORDER BY c.updated_at DESC
      LIMIT 100
    `, [OWNER, q]);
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
    return { ...found.rows[0], messages: messages.rows.reverse() };
  });
}

export async function appendMessages(id, input) {
  if (!validConversationId(id)) throw new Error('Invalid conversation id.');
  const messages = normaliseMessages(input);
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
