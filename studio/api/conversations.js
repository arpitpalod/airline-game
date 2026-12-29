import { guard } from '../lib/core.js';
import {
  archiveConversation, appendMessages, createConversation, getConversation,
  listConversations, renameConversation, unarchiveConversation
} from '../lib/history.js';

function routeSegments(value) {
  if (Array.isArray(value)) return value.flatMap(part => String(part).split('/')).filter(Boolean);
  if (typeof value === 'string') return value.split('/').filter(Boolean);
  return [];
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  try {
    const path = routeSegments(req.query?.path);
    if (path.length === 0) {
      if (req.method === 'GET') {
        const conversations = await listConversations(req.query?.q || '', req.query?.archived === 'true');
        return res.json({ conversations });
      }
      if (req.method === 'POST') {
        const conversation = await createConversation(req.body || {});
        return res.status(201).json({ conversation });
      }
      res.setHeader('Allow', 'GET, POST');
      return res.status(405).json({ error: 'Method not allowed.' });
    }

    const id = path[0];
    if (path.length > 2 || (path.length === 2 && !['messages', 'unarchive'].includes(path[1]))) {
      return res.status(404).json({ error: 'Not found.' });
    }
    if (path.length === 2 && path[1] === 'unarchive') {
      if (req.method !== 'POST') {
        res.setHeader('Allow', 'POST');
        return res.status(405).json({ error: 'Method not allowed.' });
      }
      const restored = await unarchiveConversation(id);
      return restored ? res.json({ ok: true }) : res.status(404).json({ error: 'Archived conversation not found.' });
    }
    if (path.length === 2) {
      if (req.method !== 'POST') {
        res.setHeader('Allow', 'POST');
        return res.status(405).json({ error: 'Method not allowed.' });
      }
      const result = await appendMessages(id, req.body?.messages, req.body?.drafts || []);
      return res.json(result);
    }
    if (req.method === 'GET') {
      const conversation = await getConversation(id);
      return conversation ? res.json({ conversation }) : res.status(404).json({ error: 'Conversation not found.' });
    }
    if (req.method === 'PATCH') {
      const conversation = await renameConversation(id, req.body?.title);
      return conversation ? res.json({ conversation }) : res.status(404).json({ error: 'Conversation not found.' });
    }
    if (req.method === 'DELETE') {
      const archived = await archiveConversation(id);
      return archived ? res.json({ ok: true }) : res.status(404).json({ error: 'Conversation not found.' });
    }
    res.setHeader('Allow', 'GET, PATCH, DELETE');
    return res.status(405).json({ error: 'Method not allowed.' });
  } catch (error) {
    return res.status(500).json({ error: error.message || 'Could not access conversation history.' });
  }
}
