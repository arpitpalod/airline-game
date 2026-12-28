import { guard } from '../lib/core.js';
import { createConversation, listConversations } from '../lib/history.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  try {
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
  } catch (error) {
    return res.status(500).json({ error: error.message || 'Could not access conversation history.' });
  }
}
