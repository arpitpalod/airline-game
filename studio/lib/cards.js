// The rules for build cards. No network here, so test.mjs can check them.
export const BUSY = ['building', 'testing', 'ready', 'failed'];
const WAIT = 50 * 60_000;
const clean = (value, limit) => String(value ?? '').slice(0, limit);
export const tidy = c => ({
  title: clean(c.title, 70).trim(),
  what: clean(c.what, 600),
  risk: clean(c.risk, 300),
  task: clean(c.task, 4000),
  files: (Array.isArray(c.files) ? c.files : [])
    .map(file => clean(file, 120).replace(/^\/|\/$/g, '')).filter(Boolean).slice(0, 30),
  acceptance_criteria: clean(c.acceptance_criteria, 1200),
  dependencies: (Array.isArray(c.dependencies) ? c.dependencies : [])
    .map(value => clean(value, 40)).filter(Boolean).slice(0, 20),
  estimated_cost: typeof c.estimated_cost === 'number' && Number.isFinite(c.estimated_cost) && c.estimated_cost >= 0
    ? Math.min(c.kind === 'master' ? 46.78625 : 23.393125, c.estimated_cost) : null,
  database: !!c.database,
  size: Math.min(3, Math.max(1, Math.round(c.size) || 2)),
  bundle: clean(c.bundle, 60).trim(),
  step: Math.max(0, Math.round(c.step) || 0),
  kind: ['master', 'child'].includes(c.kind) ? c.kind : 'card',
  parent_issue: Number.isSafeInteger(Number(c.parent_issue)) && Number(c.parent_issue) > 0 ? Number(c.parent_issue) : null,
  child_key: /^[a-z0-9][a-z0-9_-]{0,39}$/i.test(String(c.child_key || '')) ? String(c.child_key) : '',
  resume_child: c.resume_child === true,
  order: Math.max(0, Math.round(Number(c.order) || 0)),
  state: ['waiting', 'building', 'completed', 'failed', 'blocked'].includes(c.state) ? c.state : 'waiting',
  estimate_seconds: Math.min(3600, Math.max(15, Math.round(Number(c.estimate_seconds) || 120)))
});
const hidden = data => '<!-- card:' + JSON.stringify(data).replace(/</g, '\\u003c').replace(/>/g, '\\u003e') + ' -->';
const shown = value => String(value || '').replace(/<!--/g, '&lt;!--');
export const body = (data, model) => {
  const lines = [
    '**What changes:** ' + data.what,
    '',
    '**Could break:** ' + data.risk
  ];
  if (data.acceptance_criteria) lines.push('', '**Acceptance criteria:**', data.acceptance_criteria);
  lines.push('', '**Estimated model cost:** ' + (typeof data.estimated_cost === 'number' ? '₹' + data.estimated_cost.toFixed(6) : 'not supplied'));
  lines.push('', '**Task:**', data.task);
  return shown(lines.join('\n')) + '\n\n' + hidden(data) + (model ? '\n<!-- model:' + model + ' -->' : '');
};
export function read(issue) {
  const marker = [...String(issue.body || '').matchAll(/<!-- card:(\{[\s\S]*?\}) -->/g)].pop();
  try {
    const data = JSON.parse(marker[1]);
    return {
      ...tidy(data),
      children: Array.isArray(data.children) ? data.children : [],
      started: data.started || null,
      fixing: data.fixing || null,
      model: data.model || null,
      number: issue.number,
      id: issue.id,
      title: issue.title,
      url: issue.html_url,
      closed: issue.state === 'closed'
    };
  } catch { return null; }
}
export const ours = (pr, repo) => pr.head.repo?.full_name === repo;
export const prFor = (number, prs, kind = 'card') => prs.find(pr =>
  kind === 'master'
    ? pr.head.ref.startsWith('opencode/master' + number + '-')
    : pr.head.ref.startsWith('opencode/issue' + number + '-')
);
export function readProgress(comments) {
  const list = Array.isArray(comments) ? comments : [];
  const markers = list.flatMap(comment =>
    [...String(comment.body || '').matchAll(/<!-- studio-build-progress:(\{[\s\S]*?\}) -->/g)]);
  const marker = markers.at(-1);
  if (!marker) return null;
  try {
    const value = JSON.parse(marker[1]);
    if (typeof value.phase !== 'string') return null;
    // The workflow posts a plain-text terminal failure after its last progress marker.
    // Promote that explicit signal instead of waiting for the 50-minute stale-run timeout.
    const markerIndex = list.findIndex(comment => String(comment.body || '').includes(marker[0]));
    const laterComments = list.slice(Math.max(0, markerIndex + 1));
    const failureComment = laterComments.find(comment =>
      /(?:build|workflow|child build) did not finish successfully|workflow run failed|build failed/i.test(String(comment.body || '')));
    if (failureComment) {
      value.state = 'failed';
      value.color = 'red';
      value.detail = String(failureComment.body || value.detail || 'Build failed.').slice(0, 1200);
    }
    const blockers = list.flatMap(comment =>
      [...String(comment.body || '').matchAll(/<!-- studio-build-blocker:(\{[\s\S]*?\}) -->/g)]);
    if (blockers.length && ['blocked', 'failed'].includes(value.state)) {
      try { value.blocker = JSON.parse(blockers.at(-1)[1]); } catch {}
    }
    return value;
  } catch { return null; }
}
export function stage(card, pr, now = Date.now(), progress = null) {
  if (card.closed) return 'done';
  if (['failed', 'blocked'].includes(progress?.state)) return 'failed';
  if (card.kind === 'child') {
    if (progress?.state === 'completed') return 'done';
    if (progress?.state === 'failed' || progress?.state === 'blocked') return 'failed';
    if (progress?.state === 'building' || progress?.state === 'fixing') return 'building';
    return 'backlog';
  }
  if (card.kind === 'master' && ['failed', 'blocked'].includes(progress?.state)) return 'failed';
  const waiting = card.started && now - Date.parse(card.started) < WAIT;
  if (pr) {
    if (waiting && card.fixing === pr.sha) return 'building';
    return pr.state === 'passed' ? 'ready' : pr.state === 'failed' ? 'failed' : 'testing';
  }
  return !card.started ? 'backlog' : waiting ? 'building' : 'failed';
}
const under = (a, b) => a === b || b.startsWith(a + '/');
export const clash = (a, b) => (a.database && b.database) || !a.files.length || !b.files.length
  || a.files.includes('**') || b.files.includes('**')
  || a.files.some(x => b.files.some(y => under(x, y) || under(y, x)));
export function blocker(card, all) {
  const open = all.filter(other => other.number !== card.number && other.stage !== 'done');
  const first = open.find(other => card.bundle && other.bundle === card.bundle && other.step < card.step)
    || open.find(other => BUSY.includes(other.stage) && clash(card, other));
  return first ? 'Waiting for "' + first.title + '" to finish' : '';
}
export function merge(cards) {
  const sorted = [...cards].sort((a, b) => a.step - b.step);
  return tidy({
    title: sorted[0].bundle,
    bundle: '',
    step: 0,
    size: 3,
    database: sorted.some(card => card.database),
    what: sorted.map(card => card.what).join(' '),
    risk: sorted.map(card => card.risk).join(' '),
    files: sorted.some(card => !card.files.length) ? [] : [...new Set(sorted.flatMap(card => card.files))],
    task: 'Do these steps in order, in one change:\n' + sorted.map((card, index) =>
      (index + 1) + '. ' + card.title + ': ' + card.task).join('\n')
  });
}
export function isExplicitBuildIntent(messages) {
  const list = Array.isArray(messages) ? messages : [];
  const last = [...list].reverse().find(message => message?.role === 'user');
  const content = typeof last?.content === 'string' ? last.content : '';
  if (!content.trim()) return false;
  const recoveryChat = list.some(message =>
    message?.role === 'user' && typeof message.content === 'string' && message.content.includes('STUDIO_CHILD_RECOVERY'));
  if (recoveryChat && /^(?:yes[, ]+)?(?:apply|resume|go ahead|use that|use option|proceed with)\b/i.test(content.trim())) return true;
  return /(?:^|\n)\s*(?:#{1,6}\s*)?(?:build card|task for the builder)\s*:/i.test(content)
    || /\b(?:here is|here's) (?:the )?build card\b/i.test(content)
    || /\b(?:create|make|draft|propose) (?:a )?build card\b/i.test(content)
    || /\b(?:add|put) (?:this|it|the card) (?:to|into) (?:the )?backlog\b/i.test(content)
    || /\b(?:build|implement) (?:this|it|the following)\b/i.test(content);
}
export function buildProgress(card) {
  const issueCreated = Number.isSafeInteger(Number(card?.number)) && Number(card.number) > 0;
  const pullRequestCreated = !!card?.pr;
  return {
    issue_created: issueCreated,
    pull_request_created: pullRequestCreated,
    percent: pullRequestCreated ? 100 : issueCreated ? 50 : 0,
    phase: pullRequestCreated ? 'pull_request' : card?.stage === 'building' ? 'building' : 'waiting'
  };
}
export function aggregateBuildProgress(children) {
  const list = Array.isArray(children) ? children : [];
  const progress = list.map(buildProgress);
  const total = progress.length;
  return {
    total,
    issue_created: progress.filter(item => item.issue_created).length,
    pull_requests_created: progress.filter(item => item.pull_request_created).length,
    percent: total ? Math.round(progress.reduce((sum, item) => sum + item.percent, 0) / total) : 0
  };
}
