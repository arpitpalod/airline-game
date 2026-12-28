import { guard } from '../../lib/core.js';
import {
  createConversation, listConversations, archiveConversation,
  getConversation, renameConversation, appendMessages
} from '../../lib/history.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  try {
    const path = Array.isArray(req.query?.path) ? req.query.path : [];
    if (path.length === 0) {
      if (req.method === 'GET') {
        const conversations = await listConversations(req.query?.q || '');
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
    if (!id || path.length > 2 || (path.length === 2 && path[1] !== 'messages')) {
      return res.status(404).json({ error: 'Not found.' });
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
