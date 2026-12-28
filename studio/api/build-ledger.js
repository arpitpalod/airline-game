import { createHash } from 'node:crypto';
import { REPO } from '../lib/core.js';
import { getBuildLedger, reserveBuildSpend, settleBuildSpend, finalizeBuildLedger } from '../lib/build-ledger-store.js';

const OWNER = REPO.split('/')[0];
const authCache = new Map();
async function authenticate(req) {
  const token = /^Bearer (.+)$/i.exec(String(req.headers.authorization || ''))?.[1] || '';
  if (!token) return false;
  const fingerprint = createHash('sha256').update(token).digest('hex');
  const cached = authCache.get(fingerprint);
  if (cached && cached.expires_at > Date.now()) return cached.valid;
  const headers = { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28' };
  const [userResponse, repoResponse] = await Promise.all([
    fetch('https://api.github.com/user', { headers }),
    fetch('https://api.github.com/repos/' + REPO, { headers })
  ]);
  if (!userResponse.ok || !repoResponse.ok) return false;
  const [user, repository] = await Promise.all([userResponse.json(), repoResponse.json()]);
  const valid = user.login === OWNER && repository.full_name?.toLowerCase() === REPO.toLowerCase();
  authCache.set(fingerprint, { valid, expires_at: Date.now() + 5 * 60_000 });
  return valid;
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ error: 'Method not allowed.' });
  }
  try {
    if (!await authenticate(req)) return res.status(401).json({ error: 'A valid repository-owner GitHub token is required.' });
    const input = req.body || {};
    let data;
    if (input.action === 'snapshot') data = await getBuildLedger(input);
    else if (input.action === 'reserve') data = await reserveBuildSpend(input);
    else if (input.action === 'settle') data = await settleBuildSpend(input);
    else if (input.action === 'finalize') data = await finalizeBuildLedger(input);
    else return res.status(400).json({ error: 'Unknown build ledger action.' });
    return res.status(200).json({ ok: true, ...data });
  } catch (error) {
    const message = String(error?.message || 'Build ledger request failed.');
    const status = /budget|threshold|blocked|approval|over.?budget/i.test(message) ? 402 : 400;
    return res.status(status).json({ error: message });
  }
}
