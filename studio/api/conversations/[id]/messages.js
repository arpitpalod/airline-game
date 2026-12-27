import { guard } from '../../../lib/core.js';
import { appendMessages } from '../../../lib/history.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  try {
    if (req.method !== 'POST') {
      res.setHeader('Allow', 'POST');
      return res.status(405).json({ error: 'Method not allowed.' });
    }
    const result = await appendMessages(req.query?.id, req.body?.messages, req.body?.drafts || []);
    return res.json(result);
  } catch (error) {
    return res.status(500).json({ error: error.message || 'Could not save messages.' });
  }
}
