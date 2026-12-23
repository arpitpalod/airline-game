import { guard, gh } from '../lib/core.js';
const NEEDED = ['game-rules', 'app'];
const RISK = [[/^supabase\/migrations\//, 'Changes the live database'], [/^supabase\/functions\//, 'Changes server code'],
  [/^(\.github|tools\/pgtest|tools\/localstack)\//, 'Changes the checks themselves. Look carefully']];
async function review(p) {
  const [files, { check_runs }] = await Promise.all([gh(`/pulls/${p.number}/files?per_page=100`), gh(`/commits/${p.head.sha}/check-runs`)]);
  const done = NEEDED.map(n => check_runs.find(c => c.name === n));
  const state = done.some(c => c && c.status === 'completed' && c.conclusion !== 'success') ? 'failed'
    : done.every(c => c?.conclusion === 'success') ? 'passed' : 'running';
  const warnings = RISK.filter(([re]) => files.some(f => re.test(f.filename) || re.test(f.previous_filename || ''))).map(r => r[1]);
  if (files.length >= 100) warnings.push('Very large change: not all files were looked at');
  return { number: p.number, title: p.title, url: p.html_url, sha: p.head.sha, state, warnings, files: files.length };
}
export default async function handler(req, res) {
  if (!guard(req, res)) return;
  try {
    if (req.method === 'GET') {
      const prs = await gh('/pulls?state=open&base=main&per_page=10');
      return res.json({ list: await Promise.all(prs.map(review)) });
    }
    const { action, task, model, number, sha } = req.body;
    if (action === 'build') {
      if (!/^[\w.\-/]+$/.test(model)) throw new Error('Pick a model.');
      const issue = await gh('/issues', 'POST', { title: task.split('\n')[0].slice(0, 70), body: `${task}\n\n<!-- model:${model} -->` });
      await gh(`/issues/${issue.number}/comments`, 'POST', { body: '/oc Do the task in this issue and open a pull request. Follow CLAUDE.md. Add a check for the new behaviour. Never weaken or delete an existing check.' });
      return res.json({ url: issue.html_url });
    }
    if (action === 'approve') {
      const r = await review(await gh(`/pulls/${+number}`));
      if (r.sha !== sha) throw new Error('It changed since you looked. Refresh.');
      if (r.state !== 'passed') throw new Error('Checks have not passed.');
      await gh(`/pulls/${+number}/merge`, 'PUT', { sha });
      return res.json({ ok: true });
    }
    res.status(400).json({ error: 'Unknown action' });
  } catch (e) { res.status(500).json({ error: e.message }); }
}
