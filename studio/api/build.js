import { guard, gh, REPO } from '../lib/core.js';
import { tidy, body, read, ours, prFor, stage, blocker, merge, readProgress } from '../lib/cards.js';
const NEEDED = ['game-rules', 'app'];
const RISK = [[/^supabase\/migrations\//, 'Changes the live database'], [/^supabase\/functions\//, 'Changes server code'],
  [/^studio\//, 'Changes this studio itself. Look carefully'],
  [/^(\.github|tools\/pgtest|tools\/localstack)\//, 'Changes the checks themselves. Look carefully']];
const DO = '/oc Do the task in this issue and open a pull request. Follow CLAUDE.md. Add a check for the new behaviour. Never weaken or delete an existing check.';

async function review(p) {
  const [files, { check_runs }] = await Promise.all([gh(`/pulls/${p.number}/files?per_page=100`), gh(`/commits/${p.head.sha}/check-runs`)]);
  const done = NEEDED.map(n => check_runs.find(c => c.name === n));
  const failed = check_runs.filter(c => c.status === 'completed' && !['success', 'skipped', 'neutral'].includes(c.conclusion)).map(c => c.name);
  const state = done.some(c => c && c.status === 'completed' && c.conclusion !== 'success') ? 'failed'
    : done.every(c => c?.conclusion === 'success') ? 'passed' : 'running';
  const warnings = RISK.filter(([re]) => files.some(f => re.test(f.filename) || re.test(f.previous_filename || ''))).map(r => r[1]);
  if (files.length >= 100) warnings.push('Very large change: not all files were looked at');
  return { number: p.number, title: p.title, url: p.html_url, sha: p.head.sha, state, failed, warnings, files: files.length };
}

async function board() {
  const owner = REPO.split('/')[0];
  const [issues, prs] = await Promise.all([
    gh(`/issues?creator=${owner}&state=open&per_page=100`),
    gh('/pulls?state=open&base=main&per_page=30')]);
  const mine = prs.filter(p => ours(p, REPO));
  const used = new Set();
  const cards = await Promise.all(issues.filter(i => !i.pull_request).map(read).filter(Boolean).map(async c => {
    const p = prFor(c.number, mine);
    if (p) used.add(p.number);
    const pr = p && await review(p);
    const currentStage = stage(c, pr);
    const progress = ['building', 'testing'].includes(currentStage)
      ? readProgress(await gh(`/issues/${c.number}/comments?per_page=100`))
      : null;
    return { ...c, pr, progress, stage: currentStage };
  }));
  cards.sort((a, b) => a.number - b.number);
  for (const c of cards) c.wait = c.stage === 'backlog' ? blocker(c, cards) : '';
  const others = await Promise.all(mine.filter(p => !used.has(p.number)).slice(0, 8).map(review));
  return { cards, others };
}

const add = d => gh('/issues', 'POST', { title: d.title, body: body(d) });
const comment = (n, text) => gh(`/issues/${n}/comments`, 'POST', { body: text });
const close = (n, reason) => gh(`/issues/${n}`, 'PATCH', { state: 'closed', state_reason: reason });
const save = (c, extra, model) => {
  const d = { ...tidy(c), started: c.started, fixing: c.fixing, ...extra };
  return gh(`/issues/${c.number}`, 'PATCH', { body: body(d, model || c.model) });
};
async function verifyNoFreshOverlap(number) {
  const fresh = await board();
  const claimed = fresh.cards.find(c => c.number === number);
  if (!claimed) throw new Error('The build card disappeared. Refresh and try again.');
  const conflict = blocker(claimed, fresh.cards);
  if (conflict) throw new Error(conflict + '. Another build has claimed overlapping files; wait for it to finish.');
}
async function start(c, model) {
  await save(c, { started: new Date().toISOString(), fixing: null, model }, model);
  try {
    await verifyNoFreshOverlap(c.number);
    await comment(c.number, DO);
  } catch (e) {
    try { await save(c, { started: null, fixing: null, model }, model); } catch {}
    throw new Error(`Build was not started: ${e.message}`);
  }
}

export default async function handler(req, res) {
  if (!guard(req, res)) return;
  try {
    if (req.method === 'GET') return res.json(await board());
    const { action, cards: news, number, sha, model, bundle } = req.body;
    if (action === 'add') {
      const list = (Array.isArray(news) ? news : []).slice(0, 8).map(tidy).filter(c => c.title && c.task);
      if (!list.length) throw new Error('Nothing to add.');
      for (const d of list) await add(d); // one by one, so numbers follow the order
      return res.json({ added: list.length });
    }
    const { cards, others } = await board();
    const card = cards.find(c => c.number === +number);
    if (['build', 'together', 'fix'].includes(action) && !/^[\w.\-/]+$/.test(model)) throw new Error('Pick a model.');
    if (action === 'build') {
      if (card?.stage !== 'backlog') throw new Error('It is not in the backlog. Refresh.');
      if (card.wait) throw new Error(card.wait);
      await start(card, model);
    } else if (action === 'together') {
      const set = cards.filter(c => c.bundle === bundle && bundle);
      if (set.length < 2 || set.some(c => c.stage !== 'backlog')) throw new Error('Build the rest one by one.');
      const d = merge(set);
      const wait = blocker({ ...d, number: 0 }, cards.filter(c => c.bundle !== bundle));
      if (wait) throw new Error(wait);
      const issue = await add(d);
      for (const c of set) await close(c.number, 'not_planned');
      await start({ ...d, number: issue.number }, model);
    } else if (action === 'fix') {
      if (!card || !['failed', 'ready'].includes(card.stage)) throw new Error('Nothing to fix. Refresh.');
      await save(card, { started: new Date().toISOString(), fixing: card.pr?.sha, model }, model);
      try {
        await verifyNoFreshOverlap(card.number);
        if (card.pr) await comment(card.pr.number, `/oc ${card.pr.failed.length ? `These checks failed: ${card.pr.failed.join(', ')}. Run them, find the cause and fix it.` : 'This cannot go live, probably because main moved. Bring the branch up to date and fix any clash.'} Never weaken or delete an existing check.`);
        else await comment(card.number, DO);
      } catch (e) {
        try { await save(card, { started: null, fixing: null, model }, model); } catch {}
        throw new Error(`Build fix was not started: ${e.message}`);
      }
    } else if (action === 'approve') {
      const pr = card ? card.pr : others.find(p => p.number === +number);
      if (!pr || pr.sha !== sha) throw new Error('It changed since you looked. Refresh.');
      if (pr.state !== 'passed') throw new Error('Checks have not passed.');
      await gh(`/pulls/${pr.number}/merge`, 'PUT', { sha });
      if (card) await close(card.number, 'completed');
    } else if (action === 'drop') {
      if (!card) throw new Error('Card not found. Refresh.');
      if (card.pr) await gh(`/pulls/${card.pr.number}`, 'PATCH', { state: 'closed' });
      await close(card.number, 'not_planned');
    } else return res.status(400).json({ error: 'Unknown action' });
    res.json({ ok: true });
  } catch (e) { res.status(500).json({ error: e.message }); }
}
