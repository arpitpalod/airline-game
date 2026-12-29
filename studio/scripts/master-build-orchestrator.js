import { execFileSync } from 'node:child_process';
import { appendFileSync, readFileSync } from 'node:fs';
import { body, tidy } from '../lib/cards.js';

const repo = process.env.GH_REPOSITORY;
if (!repo) throw new Error('GH_REPOSITORY is required.');
const run = (args, input) => execFileSync('gh', args, { encoding: 'utf8', input, stdio: ['pipe', 'pipe', 'inherit'] }).trim();
const api = (method, path, payload) => {
  const args = ['api'];
  if (method !== 'GET') args.push('--method', method);
  args.push(path);
  if (payload) args.push('--input', '-');
  return JSON.parse(run(args, payload ? JSON.stringify(payload) : undefined) || '{}');
};
const issue = number => api('GET', 'repos/' + repo + '/issues/' + number);
const marker = value => {
  const found = String(value || '').match(/<!-- card:(\{[\s\S]*?\}) -->/);
  if (!found) throw new Error('The GitHub Issue does not contain valid Studio card metadata.');
  return JSON.parse(found[1]);
};
const modelFrom = value => String(value || '').match(/<!-- model:([A-Za-z0-9._/-]+) -->/)?.[1] || 'z-ai/glm-5.3-flash';
const output = values => {
  const file = process.env.GITHUB_OUTPUT;
  if (!file) throw new Error('GITHUB_OUTPUT is unavailable.');
  appendFileSync(file, Object.entries(values).map(([key, value]) => key + '=' + String(value ?? '')).join('\n') + '\n');
};
const slug = value => String(value || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40) || 'build';

async function createChild(masterNumber, plan, model) {
  const child = tidy({
    ...plan, kind: 'child', parent_issue: masterNumber,
    child_key: plan.child_key, order: plan.order, state: 'waiting',
    estimate_seconds: plan.estimate_seconds || 53
  });
  const created = api('POST', 'repos/' + repo + '/issues', {
    title: child.title,
    body: body(child, model)
  });
  try {
    api('POST', 'repos/' + repo + '/issues/' + masterNumber + '/sub_issues', { sub_issue_id: created.id });
  } catch (error) {
    try { api('PATCH', 'repos/' + repo + '/issues/' + created.number, { state: 'closed', state_reason: 'not_planned' }); } catch {}
    throw new Error('Created child Issue #' + created.number + ' but could not link it to master #' + masterNumber + ': ' + error.message);
  }
  return created;
}
function existingChildren(masterNumber) {
  const list = api('GET', 'repos/' + repo + '/issues/' + masterNumber + '/sub_issues?per_page=100');
  return (Array.isArray(list) ? list : []).map(item => issue(item.number));
}
function childProgress(childNumber) {
  const comments = api('GET', 'repos/' + repo + '/issues/' + childNumber + '/comments?per_page=100');
  const markers = (Array.isArray(comments) ? comments : []).flatMap(comment =>
    [...String(comment.body || '').matchAll(/<!-- studio-build-progress:(\{[\s\S]*?\}) -->/g)]);
  if (!markers.length) return null;
  try { return JSON.parse(markers.at(-1)[1]); } catch { return null; }
}

async function resolve() {
  const event = JSON.parse(readFileSync(process.env.EVENT_PATH || process.env.GITHUB_EVENT_PATH, 'utf8'));
  const eventIssue = event.issue;
  if (!eventIssue || eventIssue.pull_request) throw new Error('Master-child builds must be triggered from a parent or child Issue.');
  const eventCard = marker(eventIssue.body);
  let masterNumber, masterIssue, master, childIssue, child, model;
  let masterStart = false;
  if (eventCard.kind === 'master') {
    masterNumber = eventIssue.number;
    masterIssue = eventIssue;
    master = eventCard;
    const linked = existingChildren(masterNumber);
    const commentText = String(event.comment?.body || '');
    masterStart = linked.length === 0 && !/\/oc\s+fix/i.test(commentText);
    const plans = [...(master.children || [])].sort((a, b) => Number(a.order) - Number(b.order));
    if (!plans.length) throw new Error('Master Issue has no planned child tasks.');
    const fixKey = commentText.match(/\/oc\s+fix\s+([a-z0-9_-]+)/i)?.[1];
    let plan;
    if (fixKey) plan = plans.find(item => item.child_key === fixKey);
    else {
      for (const candidate of plans) {
        const existing = linked.find(item => {
          try { return marker(item.body).child_key === candidate.child_key; } catch { return false; }
        });
        const progress = existing ? childProgress(existing.number) : null;
        if (progress?.state === 'failed' || progress?.state === 'blocked') {
          throw new Error('Master is paused at failed child ' + candidate.child_key + '. Use Fix It for that child.');
        }
        if (progress?.state !== 'completed') { plan = candidate; break; }
      }
    }
    if (!plan) throw new Error('All children are complete. The master PR should already exist.');
    childIssue = linked.find(item => {
      try { return marker(item.body).child_key === plan.child_key; } catch { return false; }
    });
    if (!childIssue) childIssue = await createChild(masterNumber, plan, modelFrom(eventIssue.body));
    child = marker(childIssue.body);
    model = modelFrom(eventIssue.body);
  } else if (eventCard.kind === 'child') {
    childIssue = eventIssue;
    child = eventCard;
    masterNumber = Number(child.parent_issue);
    masterIssue = issue(masterNumber);
    master = marker(masterIssue.body);
    model = modelFrom(masterIssue.body) || modelFrom(eventIssue.body);
  } else {
    output({ is_master_child: 'false', card_number: eventIssue.number });
    return;
  }
  const plan = (master.children || []).find(item => item.child_key === child.child_key);
  if (!plan) throw new Error('Child task is not present in its parent master plan.');
  const branch = 'opencode/master' + masterNumber + '-' + slug(masterIssue.title);
  const prs = JSON.parse(run(['pr', 'list', '--repo', repo, '--head', branch, '--state', 'open', '--json', 'number,url']));
  output({
    is_master_child: 'true',
    master_number: masterNumber,
    card_number: childIssue.number,
    card_title_b64: Buffer.from(childIssue.title || '').toString('base64'),
    card_body_b64: Buffer.from(childIssue.body || '').toString('base64'),
    child_key: child.child_key,
    child_index: child.order,
    child_count: (master.children || []).length,
    branch,
    model: 'openrouter/' + model,
    is_pr: 'false',
    pr_number: prs[0]?.number || '',
    comment_b64: Buffer.from(event.comment?.body || '').toString('base64'),
    master_start: masterStart ? 'true' : 'false',
    master_estimate_seconds: Math.max(300, (master.children || []).length * 300)
  });
}

async function advance() {
  const masterNumber = Number(process.env.MASTER_NUMBER);
  const childIndex = Number(process.env.CHILD_INDEX);
  const childCount = Number(process.env.CHILD_COUNT);
  const masterIssue = issue(masterNumber);
  const master = marker(masterIssue.body);
  const nextIndex = childIndex + 1;
  if (nextIndex < childCount) {
    const plan = (master.children || []).find(item => Number(item.order) === nextIndex);
    if (!plan) throw new Error('The next child is missing from the master plan.');
    const linked = existingChildren(masterNumber);
    let next = linked.find(item => {
      try { return marker(item.body).child_key === plan.child_key; } catch { return false; }
    });
    if (!next) next = await createChild(masterNumber, plan, modelFrom(masterIssue.body));
    // Parent issue is the queue trigger and concurrency key for every child.
    api('POST', 'repos/' + repo + '/issues/' + masterNumber + '/comments', {
      body: '/oc continue after ' + plan.child_key + '. Execute the next incomplete child only.'
    });
    output({ master_complete: 'false', next_child: next.number });
    return;
  }
  const branch = process.env.BRANCH;
  const existing = JSON.parse(run(['pr', 'list', '--repo', repo, '--head', branch, '--state', 'open', '--json', 'number,url']));
  let pr = existing[0];
  if (!pr) {
    const children = existingChildren(masterNumber);
    const links = children.map(item => '- #' + item.number + ' ' + item.title).join('\n');
    const bodyText = [
      '## Master build',
      'This pull request contains the sequentially accumulated commits from every child task.',
      '',
      '### Child Issues',
      links,
      '',
      '### Review contract',
      '- Every child was implemented and validated in sequence on this integration branch.',
      '- Child commits are preserved individually; use a merge commit, not squash.',
      '- This pull request closes the parent master Issue after merge.',
      '',
      'Closes #' + masterNumber
    ].join('\n');
    const url = run(['pr', 'create', '--repo', repo, '--base', 'main', '--head', branch, '--title', masterIssue.title, '--body', bodyText]);
    pr = { url };
  }
  output({ master_complete: 'true', pr_url: pr.url || '' });
}

const action = process.argv[2];
if (action === 'resolve') await resolve();
else if (action === 'advance') await advance();
else throw new Error('Use resolve or advance.');
