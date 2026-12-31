// Capability-based investigation contracts. Source observations are not owner-approved facts.
export const CAPABILITIES = Object.freeze({
  documentation: ['project_map','search_project_documents','search_project_memory','list_files','search_file','read_file'],
  repository: ['project_map','list_files','search_file','read_file'],
  database: ['inspect_database','get_database_catalogue','search_database_context','search_business_dictionary','inspect_business_dictionary','query_database'],
  delivery: ['list_project_issues','inspect_project_issue','list_project_pull_requests','inspect_project_pull_request','list_project_workflow_runs','inspect_project_workflow_run'],
  runtime: ['inspect_production_game']
});
export const CAPABILITY_OWNER = Object.freeze({documentation:'rules',repository:'project',database:'data',delivery:'project',runtime:'game'});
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
  const result = {...task, status, summary:String(handoff?.summary || '').slice(0,1200),
    findings:(handoff?.findings || []).slice(0,12).map(f=>({
      claim:String(f.claim||'').slice(0,600), source:String(f.source||'').slice(0,400),
      status:'unverified', reported_status:f.status, confidence:f.confidence
    })),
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

/** Draft documentation is deliberately separate from approved project memory.
 * Findings are model-reported leads; source references must be rechecked before approval.
 */
export function draftKnowledgeFromTask(task) {
  if (!task || !Object.hasOwn(CAPABILITIES, task.capability) || !['completed','partial'].includes(task.status)) return [];
  const seen = new Set();
  return (task.findings || []).filter(f => {
    if (!f?.claim?.trim() || !f?.source?.trim()) return false;
    const key = f.source.trim().toLowerCase() + '\\n' + f.claim.trim().toLowerCase();
    if (seen.has(key)) return false;
    seen.add(key); return true;
  }).slice(0, 12).map(f => ({
    capability: task.capability, task_id: task.task_id,
    title: task.question.slice(0, 140), body: f.claim.slice(0, 600),
    source: f.source.slice(0, 400), status: 'draft_unverified',
    reported_status: f.reported_status || 'unverified'
  }));
}
