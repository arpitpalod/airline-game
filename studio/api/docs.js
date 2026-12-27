import { guard } from '../lib/core.js';
import { getProjectDocument, listProjectDocuments, searchProjectDocuments } from '../lib/project-documents.js';

export default async function handler(req, res) {
  if (!guard(req, res)) return;
  if (req.method !== 'GET') return res.status(405).json({ error: 'Method not allowed.' });
  try {
    const query = String(req.query?.q || '').trim();
    const id = String(req.query?.doc || '').trim();
    res.setHeader('Cache-Control', 'private, max-age=60');
    if (query) {
      if (query.length > 160) return res.status(400).json({ error: 'Search is limited to 160 characters.' });
      return res.json(await searchProjectDocuments(query));
    }
    if (id) return res.json(await getProjectDocument(id));
    return res.json({ documents: listProjectDocuments(), source: 'GitHub main' });
  } catch (error) {
    return res.status(502).json({ error: error.message || 'Project documentation could not be loaded.' });
  }
}
