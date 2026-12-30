import { guard, gh, REPO } from '../lib/core.js';
import { read, tidy, body } from '../lib/cards.js';

const owner = REPO.split('/')[0];
const migrationPath = p => /^supabase\/migrations\//.test(p);

async function history() {
  const [issues, pulls] = await Promise.all([
    gh('/issues?creator=' + encodeURIComponent(owner) + '&state=closed&per_page=100'),
    gh('/pulls?state=closed&per_page=100')
  ]);
  const merged = pulls.filter(p => p.merged_at && p.base?.ref === 'main');
  const cards = issues.filter(i => !i.pull_request).map(read).filter(card => card && card.kind !== 'child');
  const rows = [];
  for (const card of cards) {
    const branchPrefix = card.kind === 'master' ? 'opencode/master' + card.number + '-' : 'opencode/issue' + card.number + '-';
    const pr = merged.find(p => p.head?.ref?.startsWith(branchPrefix));
    if (!pr) continue;
    rows.push({
      issue_number: card.number, title: card.title, what: card.what, risk: card.risk,
      issue_url: card.url, pr_number: pr.number, pr_url: pr.html_url,
      merged_at: pr.merged_at, merge_commit_sha: pr.merge_commit_sha,
      head_sha: pr.head?.sha, status: 'merged',
      kind: card.kind, child_count: card.kind === 'master' ? (card.children || []).length : 0
    });
  }
  rows.sort((a, b) => Date.parse(b.merged_at) - Date.parse(a.merged_at));
  return rows;
}

async function findBuild(issueNumber) {
  const issue = await gh('/issues/' + issueNumber);
  const card = read(issue);
  if (!card) throw new Error('This is not a Studio build card.');
  const pulls = await gh('/pulls?state=closed&base=main&per_page=100');
  const branchPrefix = card.kind === 'master' ? 'opencode/master' + issueNumber + '-' : 'opencode/issue' + issueNumber + '-';
  const pr = pulls.find(p => p.merged_at && p.head?.ref?.startsWith(branchPrefix));
  if (!pr) throw new Error('No merged pull request was found for this build.');
  return { issue, card, pr };
}

async function assess(issueNumber) {
  const { card, pr } = await findBuild(issueNumber);
  if (!pr.merge_commit_sha) throw new Error('GitHub did not provide the merge commit. Cannot safely assess this build.');
  const mergeCommit = await gh('/commits/' + pr.merge_commit_sha);
  const baseSha = mergeCommit.parents?.[0]?.sha;
  if (!baseSha) throw new Error('Cannot identify the original base commit.');
  const [change, later] = await Promise.all([
    gh('/compare/' + baseSha + '...' + pr.merge_commit_sha),
    gh('/compare/' + pr.merge_commit_sha + '...main')
  ]);
  const files = (change.files || []).map(f => ({
    filename: f.filename, status: f.status, additions: f.additions, deletions: f.deletions
  }));
  const laterFiles = new Set((later.files || []).map(f => f.filename));
  const overlap = files.filter(f => laterFiles.has(f.filename)).map(f => f.filename);
  const migrations = files.filter(f => migrationPath(f.filename)).map(f => f.filename);
  const tooMany = files.length > 30;
  const blocked = migrations.length > 0 || tooMany || change.files?.length >= 300;
  return {
    issue_number: issueNumber, title: card.title, pr_number: pr.number, pr_url: pr.html_url,
    merge_commit_sha: pr.merge_commit_sha, base_sha: baseSha, head_sha: pr.head.sha,
    files, file_count: files.length, commit_count: change.commits?.length || 0,
    later_commit_count: later.commits?.length || 0, later_file_overlap: overlap,
    migrations, blocked,
    block_reason: migrations.length ? 'This build changed database migrations. Removing migration files does not reverse changes already applied to Supabase; database rollback needs a separately reviewed migration plan.'
      : tooMany ? 'This build changed more than 30 files. Split the rollback into smaller, explicitly reviewed changes.'
      : '',
    recommendation: overlap.length
      ? 'Later changes touch some of the same files. A revert must preserve those later edits; OpenCode must inspect each overlapping diff and cannot blindly reverse the original commit.'
      : 'No later merged changes were found in the same files. The revert still requires code review and CI.'
  };
}

export default async function handler(req, res) {
  if (!guard(req, res)) return;
  try {
    if (req.method === 'GET') return res.json({ builds: await history() });
    const { action, issue_number, confirmation, model } = req.body || {};
    if (action === 'analyze') return res.json({ assessment: await assess(Number(issue_number)) });
    if (action === 'rollback') {
      if (confirmation !== 'CREATE_REVERT_PR') throw new Error('Explicit confirmation is required.');
      if (!(model === 'auto' || /^(openrouter|sarvam|indierouter)::[A-Za-z0-9._-]+$/.test(model || ''))) throw new Error('Choose a build model.');
      const report = await assess(Number(issue_number));
      if (report.blocked) throw new Error(report.block_reason);
      const { card } = await findBuild(Number(issue_number));
      const rollback = tidy({
        title: 'Revert: ' + card.title,
        what: 'Create a reviewed code revert for the merged build PR #' + report.pr_number + '.',
        risk: 'Later changes may depend on this implementation. Preserve all unrelated and subsequent work.',
        files: report.files.map(f => f.filename),
        database: false, size: 3,
        task: [
          'Prepare a code-only revert pull request for Studio build issue #' + issue_number + '.',
          'Original merged PR: #' + report.pr_number + '. Merge commit: ' + report.merge_commit_sha + '. Original base: ' + report.base_sha + '.',
          'Inspect the full diff from original base to merge commit and all later commits on main. Do not blindly reset main or force-push.',
          'Revert only the changes introduced by this build. Preserve subsequent edits in overlapping files; resolve conflicts by retaining unrelated later behaviour.',
          'Do not modify Supabase, database rows, migrations, secrets, Vercel settings, or unrelated files. This rollback was assessed as code-only.',
          'Run relevant tests and create one revert PR against main. Explain files changed, later dependencies considered, conflicts, and residual risks. Never merge.'
        ].join('\n'),
      });
      const issue = await gh('/issues', 'POST', {
        title: rollback.title,
        body: body(rollback, model)
      });
      try {
        await gh('/issues/' + issue.number + '/comments', 'POST', {
          body: '/oc Create the reviewed code revert described in this rollback issue. Follow CLAUDE.md, inspect the original merge and all later commits, preserve later work, run checks, and open exactly one PR. Never merge.'
        });
      } catch (error) {
        throw new Error('Rollback issue #' + issue.number + ' was created, but the build trigger failed: ' + error.message + '. No revert PR has been created.');
      }
      return res.json({ ok: true, issue_number: issue.number, issue_url: issue.html_url });
    }
    return res.status(400).json({ error: 'Unknown action.' });
  } catch (error) {
    return res.status(500).json({ error: error.message || 'Build history request failed.' });
  }
}
