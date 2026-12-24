import { guard } from '../../lib/core.js';
import { archiveConversation, getConversation, renameConversation } from '../../lib/history.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  try {
    const id = req.query?.id;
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
    return res.status(500).json({ error: error.message || 'Could not access this conversation.' });
  }
}
