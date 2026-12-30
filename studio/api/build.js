import { guard, gh, REPO } from '../lib/core.js';
import { tidy, body, read, ours, prFor, stage, blocker, merge, readProgress, clash } from '../lib/cards.js';
import { claimBuildScope, updateBuildScope, releaseBuildScope, listActiveBuildScopes, getBuildLedgerOverview } from '../lib/build-ledger-store.js';
import { validateBuildPlan } from '../lib/build-governance.js';
import { finishBuildDraft } from '../lib/history.js';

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
  const [issues, prs, activeScopes] = await Promise.all([
    gh(`/issues?creator=${owner}&state=open&per_page=100`),
    gh('/pulls?state=open&base=main&per_page=50'),
    listActiveBuildScopes()
  ]);
  const mine = prs.filter(p => ours(p, REPO)), used = new Set();
  const raw = await Promise.all(issues.filter(i => !i.pull_request).map(read).filter(Boolean).map(async c => {
    const p = prFor(c.number, mine, c.kind);
    if (p) used.add(p.number);
    const pr = p && await review(p);
    const progress = (c.kind === 'master' || c.kind === 'child' || ['building', 'testing'].includes(stage(c, pr)))
      ? readProgress(await gh(`/issues/${c.number}/comments?per_page=100`)) : null;
    return { ...c, pr, progress, stage: stage(c, pr, Date.now(), progress) };
  }));
  const childrenByParent = new Map();
  for (const c of raw.filter(c => c.kind === 'child' && c.parent_issue)) {
    const list = childrenByParent.get(c.parent_issue) || [];
    list.push(c); childrenByParent.set(c.parent_issue, list);
  }
  for (const list of childrenByParent.values()) list.sort((a, b) => a.order - b.order);
  const cards = raw.filter(c => c.kind !== 'child').map(c => ({
    ...c,
    children: c.kind === 'master' ? (c.children || []).map(plan => {
      const actual = (childrenByParent.get(c.number) || []).find(child => child.child_key === plan.child_key);
      return { ...tidy(plan), ...(actual || {}), kind: 'child', parent_issue: c.number,
        number: actual?.number || null, id: actual?.id || null, title: actual?.title || plan.title,
        stage: actual?.stage || 'backlog', progress: actual?.progress || null,
        url: actual?.url || null, closed: actual?.closed || false, pr: null };
    }) : []
  }));
  const masters = cards.filter(c => c.kind === 'master');
  for (const master of masters) {
    const ledger = master.started || master.pr || master.progress
      ? await getBuildLedgerOverview(master.number) : { run: null, tasks: [] };
    const run = ledger.run;
    master.cost = {
      spent: Number(run?.master_spent_inr || 0), reserved: Number(run?.master_reserved_inr || 0),
      cap: Number(run?.master_cap_inr || 46.78625)
    };
    for (const child of master.children) {
      const task = ledger.tasks.find(item => item.child_key === child.child_key);
      child.cost = {
        spent: Number(task?.spent_inr || 0), reserved: Number(task?.reserved_inr || 0),
        cap: Number(task?.child_cap_inr || 23.393125)
      };
    }
  }
  for (const c of cards) {
    if (c.kind === 'master') {
      const scope = activeScopes.find(s => Number(s.master_issue_number) === c.number);
      c.scope_claimed = !!scope;
      const scopeConflict = activeScopes.find(scope => Number(scope.master_issue_number) !== c.number
        && clash(c, { files: scope.files || [], database: !!scope.database_scope }));
      const busyConflict = cards.find(other => other.number !== c.number
        && ['building', 'testing', 'ready', 'failed'].includes(other.stage) && clash(c, other));
      c.wait = c.stage === 'backlog' && scopeConflict
        ? 'Blocked by overlapping scope in Master Issue #' + scopeConflict.master_issue_number
        : c.stage === 'backlog' && busyConflict
          ? 'Waiting for overlapping active build “' + busyConflict.title + '”.' : '';
      for (const child of c.children) {
        const previous = c.children.find(x => x.order < child.order && x.stage !== 'done');
        child.wait = child.stage === 'backlog' && previous ? `Waiting for “${previous.title}” to complete` : '';
      }
    } else {
    const scopeConflict = activeScopes.find(scope => Number(scope.master_issue_number) !== c.number
      && clash(c, { files: scope.files || [], database: !!scope.database_scope }));
    c.wait = c.stage === 'backlog' && scopeConflict
      ? 'Blocked by overlapping build scope in Issue #' + scopeConflict.master_issue_number
      : c.stage === 'backlog' ? blocker(c, cards) : '';
  }
  }
  const others = await Promise.all(mine.filter(p => !used.has(p.number)).slice(0, 8).map(review));
  return { cards, others, active_scopes: activeScopes };
}
const add = d => gh('/issues', 'POST', { title: d.title, body: body(d) });
const comment = (n, text) => gh(`/issues/${n}/comments`, 'POST', { body: text });
const close = (n, reason) => gh(`/issues/${n}`, 'PATCH', { state: 'closed', state_reason: reason });

async function clearBlocker(issueNumber) {
  const comments = await gh('/issues/' + issueNumber + '/comments?per_page=100');
  const blocker = comments.find(item => String(item.body || '').includes('<!-- studio-build-blocker:'));
  if (blocker) {
    const bodyText = String(blocker.body || '').replace(/<!-- studio-build-blocker:\{[\s\S]*?\} -->/g, '<!-- studio-build-blocker-resolved -->');
    await gh('/issues/comments/' + blocker.id, 'PATCH', { body: bodyText + '\n\nResolved in Studio recovery chat.' });
  }
}
const save = (c, extra, model) => {
  const d = { ...tidy(c), ...(c.kind === 'master' ? { children: (c.children || []).map(tidy) } : {}), started: c.started, fixing: c.fixing, ...extra };
  return gh(`/issues/${c.number}`, 'PATCH', { body: body(d, model || c.model) });
};
async function verifyNoFreshOverlap(number) {
  const fresh = await board(), claimed = fresh.cards.find(c => c.number === number);
  if (!claimed) throw new Error('The build card disappeared. Refresh and try again.');
  const conflict = blocker(claimed, fresh.cards);
  if (conflict) throw new Error(conflict);
}
async function startLegacy(c, model) {
  await claimBuildScope({ master_issue_number: c.number, files: c.files.length ? c.files : ['**'], database_scope: c.database });
  try {
    await save(c, { started: new Date().toISOString(), fixing: null, model }, model);
    await verifyNoFreshOverlap(c.number);
    await comment(c.number, DO);
  } catch (e) {
    try { await save(c, { started: null, fixing: null, model }, model); } catch {}
    try { await releaseBuildScope(c.number, 'released'); } catch {}
    throw new Error('Build was not started: ' + e.message);
  }
}
function masterScope(master) {
  const children = master.children || [];
  return {
    files: children.some(c => !Array.isArray(c.files) || !c.files.length) ? ['**'] : [...new Set(children.flatMap(c => c.files || []))],
    database_scope: children.some(c => c.database)
  };
}
async function startMaster(master, model) {
  if (!master.children?.length) throw new Error('This master has no linked child Issues.');
  if (master.children.some(c => !['backlog', 'done'].includes(c.stage))) throw new Error('This master already has a child running or blocked. Refresh the board.');
  if (master.children.every(c => c.stage === 'done')) throw new Error('All child builds are already complete.');
  const scope = masterScope(master);
  await claimBuildScope({ master_issue_number: master.number, ...scope });
  try {
    await verifyNoFreshOverlap(master.number);
    await save(master, { started: new Date().toISOString(), fixing: null, model }, model);
    await comment(master.number, '/oc Start the sequential child workflow for this master build. Do not create a PR until every child is completed.');
  } catch (error) {
    try { await releaseBuildScope(master.number, 'released'); } catch {}
    throw error;
  }
}
async function createMaster(cards, bundle, overallTask) {
  const list = cards.map(tidy);
  const estimated = list.reduce((sum, card) => sum + (Number(card.estimated_cost) || 0), 0);
  const validation = validateBuildPlan({
    estimated_cost: estimated,
    children: list.map((child, index) => ({
      id: 'child-' + (index + 1), objective: child.what || child.title, deliverable: child.title,
      acceptance_criteria: child.acceptance_criteria, allowed_files: child.files,
      dependencies: child.dependencies || [], estimated_cost: child.estimated_cost
    }))
  });
  if (!validation.valid) throw new Error('Master build plan rejected: ' + validation.errors.join('; '));
  const files = [...new Set(list.flatMap(c => c.files))];
  const children = list.map((child, index) => ({
    ...child, kind: 'child', parent_issue: null,
    child_key: `child-${index + 1}`, order: index, state: 'waiting',
    estimate_seconds: 53
  }));
  const master = {
    ...tidy({
      kind: 'master', title: bundle || list[0].title,
      what: list.map(c => c.what || c.title).join(' '),
      risk: list.map(c => c.risk).filter(Boolean).join(' '),
      task: overallTask || 'Complete the child builds sequentially, then run final integration validation.',
      files, database: list.some(c => c.database),
      estimated_cost: estimated,
      size: 3, bundle: '', state: 'waiting', estimate_seconds: 99
    }),
    children
  };
  const parent = await add(master);
  return { master_issue: parent.number, planned_children: children.length, child_issues: [] };
}
export default async function handler(req, res) {
  if (!guard(req, res)) return;
  try {
    if (req.method === 'GET') return res.json(await board());
    const { action, cards: news, number, sha, model, bundle, overall_task, child_key, child: recoveryCard, draft_id } = req.body || {};
    if (action === 'add') {
      const list = (Array.isArray(news) ? news : []).map(tidy).filter(c => c.title && c.task);
      if (!list.length) throw new Error('Nothing to add.');
      if (list.length > 1 || bundle) return res.json({ ok: true, ...(await createMaster(list, bundle, overall_task)) });
      const issue = await add(list[0]);
      return res.json({ ok: true, added: 1, issue: issue.number });
    }
    const { cards, others } = await board();
    const card = [...cards, ...cards.flatMap(c => c.children || [])].find(c => c.number === +number);
    if (['build', 'together', 'fix', 'resume_child'].includes(action) && !(model === 'auto' || /^(openrouter|sarvam|indierouter|google_ai_studio|groq)::[A-Za-z0-9._-]+$/.test(model || ''))) throw new Error('Pick a model.');
    if (action === 'build') {
      if (card?.kind === 'master') await startMaster(card, model);
      else {
        if (card?.stage !== 'backlog') throw new Error('It is not in the backlog. Refresh.');
        if (card.wait) throw new Error(card.wait);
        await startLegacy(card, model);
      }
    } else if (action === 'together') {
      throw new Error('Grouped cards are now represented as a Master Issue with linked Child Issues. Refresh and use Build on the master.');
    } else if (action === 'fix') {
      if (!card) throw new Error('Card not found. Refresh.');
      if (card.kind === 'master') {
        await save(card, { started: card.started, fixing: null }, model);
        const failed = card.children.find(c => c.stage === 'failed');
        if (failed) await comment(card.number, '/oc fix ' + failed.child_key + ' on the existing master integration branch. Keep all earlier child commits and do not create another PR.');
        else if (card.pr?.state === 'failed' && card.children.length) {
          const last = card.children.at(-1);
          await comment(card.number, '/oc fix ' + last.child_key + ' to repair final master integration checks on the existing branch and update the same master PR.');
        } else if (card.stage === 'failed') {
          const next = card.children.find(c => c.stage !== 'done');
          if (!next) throw new Error('No incomplete child was found to resume.');
          await comment(card.number, '/oc fix ' + next.child_key + ' to resume the blocked master workflow.');
        } else throw new Error('No failed child or master PR was found.');
      } else if (card.kind === 'child') {
        if (card.stage !== 'failed') throw new Error('This child is not failed or blocked.');
        const parentIssue = await gh(`/issues/${card.parent_issue}`);
        const parentCard = read(parentIssue);
        if (!parentCard || parentCard.kind !== 'master') throw new Error('The parent Master Issue could not be loaded.');
        await save(parentCard, { started: parentCard.started, fixing: null }, model);
        await comment(card.parent_issue, '/oc fix ' + card.child_key + ' on the existing master integration branch. Preserve this child Issue and all existing commits.');
      } else {
        if (!['failed', 'ready'].includes(card.stage)) throw new Error('Nothing to fix. Refresh.');
        await save(card, { started: new Date().toISOString(), fixing: card.pr?.sha, model }, model);
        try {
          await verifyNoFreshOverlap(card.number);
          if (card.pr) await comment(card.pr.number, `/oc ${card.pr.failed.length ? `These checks failed: ${card.pr.failed.join(', ')}. Run them, find the cause and fix it.` : 'This cannot go live, probably because main moved. Bring the branch up to date and fix any clash.'} Never weaken or delete an existing check.`);
          else await comment(card.number, DO);
        } catch (e) {
          try { await save(card, { started: null, fixing: null, model }, model); } catch {}
          throw new Error(`Build fix was not started: ${e.message}`);
        }
      }

    } else if (action === 'resume_child') {
      if (!card || card.kind !== 'master' || !Array.isArray(card.children)) throw new Error('Parent Master Issue was not found.');
      const existingChild = card.children.find(item => item.child_key === child_key);
      if (!existingChild || !existingChild.number || existingChild.stage !== 'failed' || !existingChild.progress?.blocker) {
        throw new Error('This child has no active decision blocker to apply.');
      }
      if (!recoveryCard || recoveryCard.resume_child !== true
        || recoveryCard.parent_issue !== card.number || recoveryCard.child_key !== child_key) {
        throw new Error('The recovery proposal does not match the original child Issue.');
      }
      const updatedChild = tidy({
        ...existingChild, ...recoveryCard, kind: 'child', parent_issue: card.number,
        child_key, order: existingChild.order, state: 'waiting'
      });
      if (!updatedChild.title || !updatedChild.task || !updatedChild.acceptance_criteria || !updatedChild.files.length
        || updatedChild.estimated_cost === null) {
        throw new Error('The revised child needs a title, task, acceptance criteria, allowed files and a cost estimate.');
      }
      const children = card.children.map(item => item.child_key === child_key ? updatedChild : tidy(item));
      const estimated = children.reduce((sum, item) => sum + (Number(item.estimated_cost) || 0), 0);
      const validation = validateBuildPlan({
        estimated_cost: estimated,
        children: children.map(item => ({
          id: item.child_key, objective: item.what || item.title, deliverable: item.title,
          acceptance_criteria: item.acceptance_criteria, allowed_files: item.files,
          dependencies: item.dependencies || [], estimated_cost: item.estimated_cost
        }))
      });
      if (!validation.valid) throw new Error('Updated master plan is outside the approved budget or scope rules: ' + validation.errors.join('; '));
      const oldScope = masterScope(card);
      const newMaster = {
        ...card, children, files: children.some(item => !item.files.length) ? ['**'] : [...new Set(children.flatMap(item => item.files))],
        database: children.some(item => item.database), estimated_cost: estimated
      };
      const newScope = masterScope(newMaster);
      await updateBuildScope({ master_issue_number: card.number, ...newScope });
      try {
        await save(newMaster, { children, files: newMaster.files, database: newMaster.database, estimated_cost: estimated }, model);
        await save(updatedChild, { started: null, fixing: null }, model);
        await clearBlocker(existingChild.number);
      } catch (error) {
        try { await updateBuildScope({ master_issue_number: card.number, ...oldScope }); } catch {}
        try { await save(card, { children: card.children, files: card.files, database: card.database, estimated_cost: card.estimated_cost }, card.model); } catch {}
        throw new Error('Could not safely apply the recovery proposal. The original child and scope claim were restored where possible: ' + error.message);
      }
      if (draft_id) try { await finishBuildDraft(draft_id, card.number); } catch {}
      await comment(card.number, '/oc fix ' + child_key + ' on the existing master branch. The owner approved the blocker resolution in Studio chat. Preserve earlier commits and do not create another child or PR.');
      return res.json({ ok: true, master_issue: card.number, child_issue: existingChild.number });
    } else if (action === 'approve') {
      const pr = card ? card.pr : others.find(p => p.number === +number);
      if (!pr || pr.sha !== sha) throw new Error('It changed since you looked. Refresh.');
      if (pr.state !== 'passed') throw new Error('Checks have not passed.');
      await gh(`/pulls/${pr.number}/merge`, 'PUT', { sha, merge_method: 'merge' });
      if (card) {
        if (card.kind === 'master') {
          for (const child of card.children) if (child.number) await close(child.number, 'completed');
          await close(card.number, 'completed');
          await releaseBuildScope(card.number, 'completed');
        } else {
          await close(card.number, 'completed');
          await releaseBuildScope(card.number, 'completed');
        }
      }
    } else if (action === 'drop') {
      if (!card) throw new Error('Card not found. Refresh.');
      if (card.kind === 'master') {
        for (const child of card.children) if (child.number) await close(child.number, 'not_planned');
        if (card.pr) await gh(`/pulls/${card.pr.number}`, 'PATCH', { state: 'closed' });
        await close(card.number, 'not_planned');
        await releaseBuildScope(card.number, 'released');
      } else {
        if (card.pr) await gh(`/pulls/${card.pr.number}`, 'PATCH', { state: 'closed' });
        await close(card.number, 'not_planned');
        await releaseBuildScope(card.number, 'released');
      }
    } else return res.status(400).json({ error: 'Unknown action' });
    return res.json({ ok: true });
  } catch (e) { return res.status(500).json({ error: e.message }); }
}
