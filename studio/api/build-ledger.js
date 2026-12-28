import { same } from '../lib/core.js';
import {
  getBuildLedger, startBuildSession, attachBuildProviderKey,
  finalizeBuildSession, clearBuildProviderKey
} from '../lib/build-ledger-store.js';
import { createOpenRouterBuildKey, revokeOpenRouterBuildKey } from '../lib/openrouter-keys.js';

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
      let providerKey;
      try {
        providerKey = await createOpenRouterBuildKey({
          issue_number: input.issue_number, workflow_run_id: input.workflow_run_id, run_attempt: input.run_attempt
        });
        await attachBuildProviderKey(data.session_id, providerKey.key, providerKey.hash);
      } catch (error) {
        if (providerKey?.hash) try { await revokeOpenRouterBuildKey(providerKey.hash); } catch {}
        try { await finalizeBuildSession({ session_id: data.session_id, outcome: 'failed' }); } catch {}
        try { await clearBuildProviderKey(data.session_id); } catch {}
        throw error;
      }
      data = { session_id: data.session_id, expires_at: data.expires_at, run: data.run, task: data.task };
    } else if (input.action === 'finalize') {
      data = await finalizeBuildSession(input);
      if (data.provider_key_hash) {
        try { await revokeOpenRouterBuildKey(data.provider_key_hash); }
        finally { await clearBuildProviderKey(input.session_id); }
        delete data.provider_key_hash;
      }
    } else {
      return res.status(400).json({ error: 'Unknown build ledger action.' });
    }
    return res.status(200).json({ ok: true, ...data });
  } catch (error) {
    const message = String(error?.message || 'Build ledger request failed.');
    const status = /budget|threshold|blocked|approval|over.?budget|session/i.test(message) ? 402
      : /invalid|unknown action/i.test(message) ? 400 : 500;
    return res.status(status).json({ error: message });
  }
}
