import { createHash } from 'node:crypto';

// Capability-based investigation contracts. Source observations are not owner-approved facts.
export const CAPABILITIES = Object.freeze({
  documentation: ['project_map','search_project_documents','search_project_memory','list_files','search_file','read_file'],
  repository: ['project_map','list_files','search_file','read_file'],
  database: ['inspect_database','get_database_catalogue','search_database_context','search_business_dictionary','inspect_business_dictionary','query_database'],
  delivery: ['list_project_issues','inspect_project_issue','list_project_pull_requests','inspect_project_pull_request','list_project_workflow_runs','inspect_project_workflow_run'],
  runtime: ['inspect_production_game']
});
export const CAPABILITY_OWNER = Object.freeze({documentation:'rules',repository:'project',database:'data',delivery:'project',runtime:'game'});

const normalise = value => String(value || '').normalize('NFKC').toLowerCase()
  .replace(/[^\p{L}\p{N}]+/gu, ' ').trim().replace(/\s+/g, ' ');
const digest = value => createHash('sha256').update(String(value)).digest('hex');
const bounded = (value, max = 600) => String(value || '').trim().slice(0, max);

export function investigationTask({task_id, capability, question}) {
  if (typeof task_id !== 'string' || !/^[a-z0-9_-]{1,64}$/i.test(task_id) ||
      !Object.hasOwn(CAPABILITIES, capability) || typeof question !== 'string' ||
      question.trim().length < 8 || question.length > 3000) throw new Error('Invalid investigation task.');
  return {task_id, capability, question:question.trim(), status:'running'};
}

export function finishInvestigationTask(task, handoff) {
  const status = handoff?.status === 'complete' && handoff.findings?.length &&
    !handoff.unresolved_questions?.length && !handoff.limitations?.length ? 'completed'
    : handoff?.status === 'no_findings' ? 'blocked' : 'partial';
  const completed_at = new Date().toISOString();
  const result = {...task, status, completed_at, summary:bounded(handoff?.summary, 1200),
    findings:(handoff?.findings || []).slice(0,12).map(f=>({
      claim:bounded(f.claim,600), source:bounded(f.source,400),
      concept_key:bounded(f.concept_key,160), entry_id:bounded(f.entry_id,100),
      status:'unverified', reported_status:f.status, confidence:f.confidence
    })).filter(f=>f.claim && f.source),
    unresolved_questions:(handoff?.unresolved_questions || []).slice(0,8),
    limitations:(handoff?.limitations || []).slice(0,8)};
  return {...result, knowledge_drafts:draftKnowledgeFromTask(result)};
}

export function upsertInvestigationTask(tasks = [], task) {
  if (!Array.isArray(tasks) || !task?.task_id) throw new Error('Invalid task ledger.');
  const prior=tasks.find(t=>t.task_id===task.task_id);
  if (prior && (prior.capability!==task.capability || prior.question!==task.question))
    throw new Error('Task identity cannot change; use a new task id.');
  if (!prior && tasks.length>=20) throw new Error('Investigation ledger is full.');
  return [...tasks.filter(t=>t.task_id!==task.task_id),task];
}

/**
 * Stable draft identity is concept-first, not task-first or source-first.
 * Agents should carry forward concept_key/entry_id when revising an existing concept.
 * Without an explicit identity, the normalised claim is the conservative fallback.
 */
export function draftKnowledgeFromTask(task) {
  if (!task || task.capability !== 'documentation' || !['completed','partial'].includes(task.status)) return [];
  const byKey = new Map();
  for (const finding of (task.findings || []).slice(0,12)) {
    const claim = bounded(finding?.claim), source = bounded(finding?.source,400);
    if (!claim || !source) continue;
    const suppliedKey = normalise(finding.concept_key || finding.entry_id);
    const identity = suppliedKey || normalise(claim);
    if (!identity) continue;
    const knowledge_key = suppliedKey ? 'concept:' + suppliedKey : 'claim:' + identity;
    const entry_id = finding.entry_id || 'knowledge-' + digest(knowledge_key).slice(0,24);
    const existing = byKey.get(knowledge_key);
    if (existing) {
      if (!existing.source_refs.includes(source)) existing.source_refs.push(source);
      continue;
    }
    byKey.set(knowledge_key, {
      entry_id, knowledge_key, concept_key: finding.concept_key || identity,
      capability:task.capability, capabilities:[task.capability], title:task.question.slice(0,140), body:claim,
      source_refs:[source], task_ids:[task.task_id], status:'draft_unverified',
      created_at:task.completed_at || null, updated_at:task.completed_at || null,
      reported_status:finding.reported_status || 'unverified', revision:1,
      revision_history:[{revision:1,body:claim,source_refs:[source],task_id:task.task_id}]
    });
  }
  return [...byKey.values()];
}

/**
 * Merge new observations into the existing draft registry. Matching entries retain
 * their stable identity; changed bodies append a revision instead of creating a row.
 * Approved memory is intentionally outside this function and remains immutable.
 */
export function upsertKnowledgeEntries(existing = [], incoming = []) {
  if (!Array.isArray(existing) || !Array.isArray(incoming)) throw new Error('Invalid knowledge registry.');
  const entries = existing.map(entry => ({...entry,
    source_refs:[...(entry.source_refs || [])], task_ids:[...(entry.task_ids || [])],
    revision_history:[...(entry.revision_history || [])]}));
  for (const candidate of incoming) {
    if (!candidate?.knowledge_key || !candidate?.entry_id || !candidate?.body) continue;
    let index = entries.findIndex(entry => entry.entry_id === candidate.entry_id || entry.knowledge_key === candidate.knowledge_key || (entry.concept_key && normalise(entry.concept_key) === normalise(candidate.concept_key)));
    if (index < 0) {
      if (entries.length >= 24) continue; // Findings remain in the task record and can be re-derived during retrieval.
      entries.push({...candidate});
      continue;
    }
    const prior = entries[index];
    const sources = [...new Set([...(prior.source_refs || []), ...(candidate.source_refs || [])])].slice(0,5);
    const taskIds = [...new Set([...(prior.task_ids || []), ...(candidate.task_ids || [])])].slice(0,8);
    const capabilities = [...new Set([...(prior.capabilities || [prior.capability]), ...(candidate.capabilities || [candidate.capability])])];
    const changed = normalise(prior.body) !== normalise(candidate.body);
    const revision = Number.isSafeInteger(prior.revision) ? prior.revision : 1;
    const history = [...(prior.revision_history || [])];
    if (changed) history.push({revision:revision+1,body:candidate.body,source_refs:candidate.source_refs || [],task_id:candidate.task_ids?.[0] || null});
    entries[index] = {...prior, title:candidate.title || prior.title, body:candidate.body,
      created_at:prior.created_at || candidate.created_at || null,
      source_refs:sources, task_ids:taskIds, capabilities, status:'draft_unverified',
      reported_status:candidate.reported_status || prior.reported_status,
      revision:changed ? revision+1 : revision,
      revision_history:history.slice(-5), updated_at:new Date().toISOString()};
  }
  return entries;
}
