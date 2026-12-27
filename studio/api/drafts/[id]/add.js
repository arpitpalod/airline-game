import { guard, gh } from '../../../lib/core.js';
import { body } from '../../../lib/cards.js';
import { claimBuildDraft, finishBuildDraft, releaseBuildDraft } from '../../../lib/history.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  if (!guard(req, res)) return;
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ error: 'Method not allowed.' });
  }
  const id = req.query?.id;
  try {
    let draft = await claimBuildDraft(id);
    const marker = `<!-- studio-draft-id:${id} -->`;
    if (draft.alreadyAdded) return res.json({ ok: true, alreadyAdded: true, issue_number: draft.github_issue_number });
    if (draft.inProgress) {
      const existing = await gh('/issues?state=all&per_page=100');
      const found = existing.find(issue => !issue.pull_request && String(issue.body || '').includes(marker));
      if (found) {
        await finishBuildDraft(id, found.number);
        return res.json({ ok: true, alreadyAdded: true, issue_number: found.number });
      }
      const attempted = Date.parse(draft.attempted_at || 0);
      if (attempted && Date.now() - attempted < 120_000) {
        return res.status(409).json({ error: 'This draft is already being added. Wait a moment, then refresh.' });
      }
      await releaseBuildDraft(id);
      draft = await claimBuildDraft(id);
      if (draft.inProgress || draft.alreadyAdded) return res.json({ ok: true, alreadyAdded: !!draft.alreadyAdded, issue_number: draft.github_issue_number });
    }
    try {
      const existing = await gh('/issues?state=all&per_page=100');
      let issue = existing.find(item => !item.pull_request && String(item.body || '').includes(marker));
      if (!issue) {
        issue = await gh('/issues', 'POST', {
          title: draft.payload.title,
          body: marker + '\n\n' + body(draft.payload)
        });
      }
      await finishBuildDraft(id, issue.number);
      return res.status(201).json({ ok: true, issue_number: issue.number, issue_url: issue.html_url });
    } catch (error) {
      await releaseBuildDraft(id).catch(() => {});
      throw error;
    }
  } catch (error) {
    return res.status(500).json({ error: error.message || 'Could not add this draft to the backlog.' });
  }
}
