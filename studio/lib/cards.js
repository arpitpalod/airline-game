// The rules for build cards. No network here, so test.mjs can check them.
export const BUSY = ['building', 'testing', 'ready', 'failed'];
const WAIT = 50 * 60_000; // the builder is stopped by GitHub after 45 minutes
const clean = (s, n) => String(s ?? '').slice(0, n);

export const tidy = c => ({
  title: clean(c.title, 70).trim(), what: clean(c.what, 600), risk: clean(c.risk, 300), task: clean(c.task, 4000),
  files: (Array.isArray(c.files) ? c.files : []).map(f => clean(f, 120).replace(/^\/|\/$/g, '')).filter(Boolean).slice(0, 30),
  database: !!c.database, size: Math.min(3, Math.max(1, Math.round(c.size) || 2)),
  bundle: clean(c.bundle, 60).trim(), step: Math.max(0, Math.round(c.step) || 0),
});

const hidden = d => `<!-- card:${JSON.stringify(d).replace(/</g, '\\u003c').replace(/>/g, '\\u003e')} -->`;
const shown = t => t.replace(/<!--/g, ''); // chat text must not pass for our hidden notes
export const body = (d, model) =>
  `${shown(`**What changes:** ${d.what}\n\n**Could break:** ${d.risk}\n\n**Task:**\n${d.task}`)}\n\n${hidden(d)}${model ? `\n<!-- model:${model} -->` : ''}`;
export function read(issue) {
  // the last marker is ours: text above it comes from a chat
  const m = [...String(issue.body || '').matchAll(/<!-- card:(\{.*\}) -->/g)].pop();
  try { return { ...JSON.parse(m[1]), number: issue.number, title: issue.title, url: issue.html_url, closed: issue.state === 'closed' }; }
  catch { return null; }
}

// Only a change from our own copy of the code counts. A stranger's copy never does.
export const ours = (pr, repo) => pr.head.repo?.full_name === repo;
export const prFor = (n, prs) => prs.find(p => p.head.ref.startsWith(`opencode/issue${n}-`));

export function readProgress(comments) {
  const markers = (Array.isArray(comments) ? comments : [])
    .flatMap(comment => [...String(comment.body || '').matchAll(/<!-- studio-build-progress:(\{[\s\S]*?\}) -->/g)]);
  const marker = markers.at(-1);
  if (!marker) return null;
  try {
    const value = JSON.parse(marker[1]);
    return typeof value.phase === 'string' ? value : null;
  } catch { return null; }
}

export function stage(card, pr, now = Date.now()) {
  if (card.closed) return 'done';
  const waiting = card.started && now - Date.parse(card.started) < WAIT;
  if (pr) {
    if (waiting && card.fixing === pr.sha) return 'building';
    return pr.state === 'passed' ? 'ready' : pr.state === 'failed' ? 'failed' : 'testing';
  }
  return !card.started ? 'backlog' : waiting ? 'building' : 'failed';
}

const under = (a, b) => a === b || b.startsWith(a + '/');
export const clash = (a, b) => (a.database && b.database) || !a.files.length || !b.files.length
  || a.files.some(x => b.files.some(y => under(x, y) || under(y, x)));

// Why this card must wait, or '' if it can be built now.
export function blocker(card, all) {
  const open = all.filter(o => o.number !== card.number && o.stage !== 'done');
  const first = open.find(o => card.bundle && o.bundle === card.bundle && o.step < card.step)
    || open.find(o => BUSY.includes(o.stage) && clash(card, o));
  return first ? `Waiting for “${first.title}” to finish` : '';
}

export function merge(cards) {
  const s = [...cards].sort((a, b) => a.step - b.step);
  return tidy({
    title: s[0].bundle, bundle: '', step: 0, size: 3, database: s.some(c => c.database),
    what: s.map(c => c.what).join(' '), risk: s.map(c => c.risk).join(' '),
    files: s.some(c => !c.files.length) ? [] : [...new Set(s.flatMap(c => c.files))],
    task: 'Do these steps in order, in one change:\n' + s.map((c, i) => `${i + 1}. ${c.title}: ${c.task}`).join('\n'),
  });
}


// Explicit build intent is distinct from general discussion about the Build board.
// When the owner supplies a card or asks to implement/add something, Studio must
// return a structured proposal so the UI can render the Add to backlog action.
export function isExplicitBuildIntent(messages) {
  const last = [...(Array.isArray(messages) ? messages : [])].reverse().find(m => m?.role === 'user');
  const content = typeof last?.content === 'string' ? last.content : '';
  if (!content.trim()) return false;
  return /(?:^|\n)\s*(?:#{1,6}\s*)?(?:build card|task for the builder)\s*:/i.test(content)
    || /\b(?:here is|here's) (?:the )?build card\b/i.test(content)
    || /\b(?:create|make|draft|propose) (?:a )?build card\b/i.test(content)
    || /\b(?:add|put) (?:this|it|the card) (?:to|into) (?:the )?backlog\b/i.test(content)
    || /\b(?:build|implement) (?:this|it|the following)\b/i.test(content);
}


// Two explicit milestones for issue-backed build cards.
export function buildProgress(card) {
  const issueCreated = Number.isSafeInteger(Number(card?.number)) && Number(card.number) > 0;
  const pullRequestCreated = !!card?.pr;
  return { issue_created: issueCreated, pull_request_created: pullRequestCreated,
    percent: pullRequestCreated ? 100 : issueCreated ? 50 : 0,
    phase: pullRequestCreated ? 'pull_request' : card?.stage === 'building' ? 'building' : 'waiting' };
}
export function aggregateBuildProgress(children) {
  const list = Array.isArray(children) ? children : [];
  const progress = list.map(buildProgress), total = progress.length;
  return { total, issue_created: progress.filter(x => x.issue_created).length,
    pull_requests_created: progress.filter(x => x.pull_request_created).length,
    percent: total ? Math.round(progress.reduce((sum, x) => sum + x.percent, 0) / total) : 0 };
}
