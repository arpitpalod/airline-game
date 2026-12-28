import { guard, gh } from '../../../lib/core.js';
import { body, tidy } from '../../../lib/cards.js';
import { claimBuildDraft, finishBuildDraft, releaseBuildDraft } from '../../../lib/history.js';
import { validateBuildPlan } from '../../../lib/build-governance.js';

const draftMarker = id => '<!-- studio-draft-id:' + id + ' -->';
async function existingIssue(ids) {
  const issues = await gh('/issues?state=all&per_page=100');
  return issues.find(issue => !issue.pull_request && ids.every(id => String(issue.body || '').includes(draftMarker(id)))) || null;
}
function masterPayload(drafts) {
  const cards = drafts.map(d => tidy(d.payload));
  const children = cards.map((card, index) => ({
    ...card, kind: 'child', parent_issue: null, child_key: 'child-' + (index + 1),
    order: index, state: 'waiting', estimate_seconds: 53
  }));
  const files = [...new Set(cards.flatMap(card => card.files || []))];
  return {
    ...tidy({
      kind: 'master',
      title: cards[0].bundle || cards[0].title,
      what: cards.map(card => card.what || card.title).join(' '),
      risk: cards.map(card => card.risk).filter(Boolean).join(' '),
      task: 'Complete the child tasks sequentially in the order shown, then run final integration validation.',
      files: cards.some(card => !card.files.length) ? [] : files,
      database: cards.some(card => card.database),
      estimated_cost: cards.reduce((sum, card) => sum + (Number(card.estimated_cost) || 0), 0),
      size: 3, state: 'waiting', estimate_seconds: 99
    }),
    children
  };
}
async function addSingle(id, draft) {
  const marker = draftMarker(id);
  const existing = await gh('/issues?state=all&per_page=100');
  let issue = existing.find(item => !item.pull_request && String(item.body || '').includes(marker));
  if (!issue) issue = await gh('/issues', 'POST', { title: draft.payload.title, body: marker + '\n\n' + body(tidy(draft.payload)) });
  await finishBuildDraft(id, issue.number);
  return { ok: true, issue_number: issue.number, issue_url: issue.html_url };
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ error: 'Method not allowed.' });
  }
  const id = req.query?.id;
  const ids = [...new Set((Array.isArray(req.body?.draftIds) ? req.body.draftIds : [id])
    .filter(value => typeof value === 'string' && /^[0-9a-f-]{36}$/i.test(value)))];
  if (!ids.length || !ids.includes(id)) return res.status(400).json({ error: 'Valid build draft IDs are required.' });
  const claimed = [];
  try {
    for (const draftId of ids) claimed.push(await claimBuildDraft(draftId));
    const already = claimed.filter(d => d.alreadyAdded);
    if (already.length === ids.length && already.every(d => d.github_issue_number === already[0].github_issue_number)) {
      return res.json({ ok: true, alreadyAdded: true, issue_number: already[0].github_issue_number });
    }
    const found = await existingIssue(ids);
    if (found) {
      for (const draftId of ids) await finishBuildDraft(draftId, found.number);
      return res.json({ ok: true, alreadyAdded: true, issue_number: found.number, issue_url: found.html_url });
    }
    if (already.length) throw new Error('Some drafts were already added separately. Refresh the chat and add the remaining drafts as a new master.');
    if (claimed.some(d => d.inProgress)) {
      const recent = claimed.some(d => d.inProgress && Date.now() - Date.parse(d.attempted_at || 0) < 120_000);
      if (recent) return res.status(409).json({ error: 'This draft group is already being added. Wait a moment, then refresh.' });
      for (const draftId of ids) await releaseBuildDraft(draftId);
      claimed.length = 0;
      for (const draftId of ids) claimed.push(await claimBuildDraft(draftId));
    }
    if (ids.length === 1) {
      const result = await addSingle(id, claimed[0]);
      return res.status(201).json(result);
    }
    const master = masterPayload(claimed);
    const validation = validateBuildPlan({
      estimated_cost: master.estimated_cost,
      children: master.children.map(child => ({
        id: child.child_key, objective: child.what || child.title, deliverable: child.title,
        acceptance_criteria: child.acceptance_criteria, allowed_files: child.files,
        dependencies: child.dependencies || [], estimated_cost: child.estimated_cost
      }))
    });
    if (!validation.valid) throw new Error('Master build plan rejected: ' + validation.errors.join('; '));
    const markers = ids.map(draftMarker).join('\n');
    const issue = await gh('/issues', 'POST', {
      title: master.title,
      body: markers + '\n\n' + body(master)
    });
    for (const draftId of ids) await finishBuildDraft(draftId, issue.number);
    return res.status(201).json({
      ok: true, master_issue: issue.number, issue_number: issue.number,
      issue_url: issue.html_url, planned_children: master.children.length
    });
  } catch (error) {
    for (const draftId of ids) await releaseBuildDraft(draftId).catch(() => {});
    return res.status(500).json({ error: error.message || 'Could not add this draft to the backlog.' });
  }
}
