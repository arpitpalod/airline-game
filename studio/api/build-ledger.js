import { same } from '../lib/core.js';
import { getBuildLedger, startBuildSession, finalizeBuildSession } from '../lib/build-ledger-store.js';

function authenticate(req) {
  return same(String(req.headers['x-studio-build-key'] || ''), process.env.STUDIO_BUILD_SIGNING_KEY);
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ error: 'Method not allowed.' });
  }
  if (!authenticate(req)) return res.status(401).json({ error: 'Build signing authentication failed.' });
  try {
    const input = req.body || {};
    let data;
    if (input.action === 'snapshot') {
      data = await getBuildLedger(input);
    } else if (input.action === 'start') {
      data = await startBuildSession(input);
    } else if (input.action === 'finalize') {
      data = await finalizeBuildSession(input);
    } else {
      return res.status(400).json({ error: 'Unknown build ledger action.' });
    }
    return res.status(200).json({ ok: true, ...data });
  } catch (error) {
    const message = String(error?.message || 'Build ledger request failed.');
    const status = /budget|threshold|blocked|approval|over.?budget|session|provider|model/i.test(message) ? 402
      : /invalid|unknown action/i.test(message) ? 400 : 500;
    return res.status(status).json({ error: message });
  }
}
