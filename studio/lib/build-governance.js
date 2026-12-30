/**
 * Shared build-governance contract.
 * Dependency-free so Studio, GitHub Actions and OpenCode share one policy.
 * Policy/validation only: it does not itself meter or block API traffic.
 */
export const BUILD_GOVERNANCE_VERSION = 2;
export const BUILD_BUDGETS = Object.freeze({
  currency: 'INR', usd_inr_fixed_rate: 93.5725, child_hard_cap: 23.393125, master_hard_cap: 46.78625,
  warning_at: 0.70, approval_required_at: 0.85, hard_stop_at: 1
});
export const BUILD_PHASES = Object.freeze(['analysis', 'decomposition', 'implementation', 'validation', 'delivery']);
export const BUILD_CHECKPOINTS = Object.freeze(['plan_approved', 'scope_verified', 'implementation_complete', 'tests_complete', 'pull_request_ready']);
const finiteNonNegative = value => typeof value === 'number' && Number.isFinite(value) && value >= 0;
const roundMoney = value => Math.round((Number(value) + Number.EPSILON) * 1e8) / 1e8;

export function validateBuildPlan(plan, budgets = BUILD_BUDGETS) {
  const errors = [];
  if (!plan || typeof plan !== 'object') return { valid: false, errors: ['A build plan is required.'] };
  const children = Array.isArray(plan.children) ? plan.children : [];
  if (!Array.isArray(plan.children) || children.length < 1) errors.push('A plan must contain at least one child task. The budget, dependencies and acceptance criteria—not an arbitrary task-count ceiling—constrain decomposition.');
  const masterEstimate = plan.estimated_cost;
  if (!finiteNonNegative(masterEstimate)) errors.push('Master estimated_cost must be a non-negative INR amount.');
  else if (masterEstimate > budgets.master_hard_cap) errors.push('Master estimate exceeds ₹' + budgets.master_hard_cap.toFixed(6) + ' hard cap.');
  const ids = new Set();
  for (const child of children) {
    if (!child || typeof child !== 'object') { errors.push('Every child task must be an object.'); continue; }
    if (!/^[a-z0-9][a-z0-9_-]{0,39}$/i.test(String(child.id || ''))) errors.push('Each child needs a stable alphanumeric id.');
    if (ids.has(child.id)) errors.push('Child task ids must be unique: ' + child.id);
    ids.add(child.id);
    for (const field of ['objective', 'deliverable', 'acceptance_criteria']) {
      if (!(typeof child[field] === 'string' && child[field].trim())) errors.push('Child ' + (child.id || '?') + ' needs ' + field + '.');
    }
    if (child.dependencies !== undefined && !Array.isArray(child.dependencies)) errors.push('Child ' + child.id + ' dependencies must be an array.');
    if (Array.isArray(child.dependencies)) {
      const seenDependencies = new Set();
      for (const dependency of child.dependencies) {
        if (typeof dependency !== 'string' || !/^[a-z0-9][a-z0-9_-]{0,39}$/i.test(dependency)) errors.push('Child ' + child.id + ' has an invalid dependency id; use the exact stable id of another child in this plan.');
        else if (seenDependencies.has(dependency)) errors.push('Child ' + child.id + ' lists dependency ' + dependency + ' more than once.');
        seenDependencies.add(dependency);
      }
    }
    if (!Array.isArray(child.allowed_files) || child.allowed_files.length === 0) {
      errors.push('Child ' + child.id + ' needs an explicit non-empty allowed_files scope of path strings.');
    } else {
      const scopes = child.allowed_files.map(path => typeof path === 'string' ? path.trim().replaceAll(String.fromCharCode(92), '/') : '');
      const invalidScope = scopes.some(path => !path || path.startsWith('/') || /^[a-z]:/i.test(path)
        || path.includes(String.fromCharCode(0)) || path.split('/').some((part, index, parts) =>
          part === '.' || part === '..' || (!part && index !== parts.length - 1)));
      if (invalidScope) errors.push('Child ' + child.id + ' allowed_files must contain repository-relative paths without traversal or absolute-path segments.');
      if (new Set(scopes).size !== scopes.length) errors.push('Child ' + child.id + ' allowed_files must not contain duplicate paths.');
    }
    if (!finiteNonNegative(child.estimated_cost)) errors.push('Child ' + child.id + ' needs a non-negative estimated_cost.');
    else if (Number(child.estimated_cost) > budgets.child_hard_cap) errors.push('Child ' + child.id + ' estimate exceeds ₹' + budgets.child_hard_cap.toFixed(6) + ' hard cap.');
  }
  for (const child of children) for (const dependency of (Array.isArray(child?.dependencies) ? child.dependencies : [])) {
    if (!ids.has(dependency)) errors.push('Child ' + child.id + ' depends on unknown child ' + dependency + '. Use the exact id of a child declared in this same plan; the id must later be copied unchanged into that child card’s child_key.');
    if (dependency === child.id) errors.push('A child task cannot depend on itself: ' + child.id + '.');
  }
  const total = children.reduce((sum, child) => sum + (finiteNonNegative(child?.estimated_cost) ? Number(child.estimated_cost) : 0), 0);
  if (total > budgets.master_hard_cap) errors.push('Combined child estimates exceed ₹' + budgets.master_hard_cap.toFixed(6) + ' master hard cap.');
  if (finiteNonNegative(masterEstimate) && total > masterEstimate + 0.0001) errors.push('Combined child estimates exceed the master estimate.');
  const byId = new Map(children.filter(child => child && typeof child === 'object').map(child => [child.id, Array.isArray(child.dependencies) ? child.dependencies : []]));
  const visiting = new Set(), visited = new Set();
  const visit = id => {
    if (visiting.has(id)) return false;
    if (visited.has(id)) return true;
    visiting.add(id);
    for (const dependency of byId.get(id) || []) if (byId.has(dependency) && !visit(dependency)) return false;
    visiting.delete(id); visited.add(id); return true;
  };
  for (const id of ids) if (!visit(id)) { errors.push('Child dependencies must be acyclic.'); break; }
  return { valid: errors.length === 0, errors, child_estimate_total: roundMoney(total), master_estimate: finiteNonNegative(masterEstimate) ? roundMoney(masterEstimate) : null };
}
export function validateBuildCardHandoff(validatedPlan, cards) {
  const errors = [];
  const planned = Array.isArray(validatedPlan?.children) ? validatedPlan.children : [];
  if (!Array.isArray(cards) || cards.length !== planned.length) {
    errors.push('The proposed cards must contain exactly the same number of children as the validated plan.');
    return { valid: false, errors };
  }

  const plannedById = new Map(planned.map((child, index) => [child.id, { child, index }]));
  const seen = new Set();
  const sameStrings = (left, right) => {
    const a = Array.isArray(left) ? left.map(String).sort() : [];
    const b = Array.isArray(right) ? right.map(String).sort() : [];
    return a.length === b.length && a.every((value, index) => value === b[index]);
  };

  for (const card of cards) {
    const id = card?.child_key;
    if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9_-]{0,39}$/i.test(id)) {
      errors.push('Every proposed child must carry the exact validated plan id as child_key.');
      continue;
    }
    if (seen.has(id)) errors.push('The proposed cards contain duplicate child_key ' + id + '.');
    seen.add(id);

    const entry = plannedById.get(id);
    if (!entry) {
      errors.push('Proposed child_key ' + id + ' does not exist in the validated plan.');
      continue;
    }
    const { child: source, index } = entry;
    const expectedDependencies = Array.isArray(source.dependencies) ? source.dependencies : [];
    const actualDependencies = Array.isArray(card.dependencies) ? card.dependencies : [];
    if (!sameStrings(expectedDependencies, actualDependencies)) {
      errors.push('Dependencies for child ' + id + ' differ from the validated plan.');
    }
    const actualFiles = Array.isArray(card.files) ? card.files : card.allowed_files;
    if (!sameStrings(source.allowed_files, actualFiles)) {
      errors.push('File scope for child ' + id + ' differs from the validated plan.');
    }
    if (String(card.what || '').trim() !== String(source.objective || '').trim()) {
      errors.push('Objective for child ' + id + ' differs from the validated plan.');
    }
    if (String(card.title || '').trim() !== String(source.deliverable || '').trim()) {
      errors.push('Deliverable for child ' + id + ' differs from the validated plan.');
    }
    if (String(card.acceptance_criteria || '').trim() !== String(source.acceptance_criteria || '').trim()) {
      errors.push('Acceptance criteria for child ' + id + ' differ from the validated plan.');
    }
    if (!finiteNonNegative(card.estimated_cost)
      || roundMoney(card.estimated_cost) !== roundMoney(source.estimated_cost)) {
      errors.push('Estimated cost for child ' + id + ' differs from the validated plan.');
    }
    const actualOrder = Number.isInteger(card.step) ? card.step : Number.isInteger(card.order) ? card.order : index;
    if (actualOrder !== index) errors.push('Execution order for child ' + id + ' differs from the validated plan.');
  }

  for (const id of plannedById.keys()) if (!seen.has(id)) errors.push('Validated child ' + id + ' is missing from the proposed cards.');
  return { valid: errors.length === 0, errors };
}

export function budgetStatus({ spent = 0, reserved = 0, cap = BUILD_BUDGETS.child_hard_cap } = {}) {
  const used = Math.max(0, Number(spent) || 0) + Math.max(0, Number(reserved) || 0);
  const ratio = cap > 0 ? used / cap : 1;
  return { spent: roundMoney(spent), reserved: roundMoney(reserved), cap: roundMoney(cap), remaining: roundMoney(Math.max(0, cap - used)), ratio,
    status: ratio >= 1 ? 'hard_stop' : ratio >= 0.85 ? 'approval_required' : ratio >= 0.70 ? 'warning' : 'within_budget' };
}
export function buildGovernanceContext() {
  return {
    version: BUILD_GOVERNANCE_VERSION, budgets: { ...BUILD_BUDGETS }, phases: [...BUILD_PHASES],
    required_checkpoints: [...BUILD_CHECKPOINTS], enforcement_status: 'build_workflow_enforced',
    enforcement_note: 'GitHub Actions OpenCode builds use a provider-neutral server-side gateway, provider credentials resolved only from Supabase Vault, and a private Supabase ledger denominated exclusively in INR. The frozen conversion is ₹93.5725 per USD; child and master hard caps are ₹23.393125 and ₹46.78625. Reservations, GST-inclusive actual-cost reconciliation, the 70% warning, 85% owner-approval threshold and 100% hard stop apply before every subsequent request. Normal Studio chat is separately accounted for in INR.',
    rules: [
      'The target master cap is ₹46.78625 and includes planning, decomposition, every child task, implementation, validation and recovery. Ordinary Studio chat before Build It is separately accounted for; dedicated OpenCode planning/decomposition uses this same metered gateway.',
      'No child may exceed its ₹23.393125 hard cap; no child may borrow another child budget.',
      'Do not start a child unless its estimate fits both its child cap and the remaining master budget.',
      'At 70% emit a warning; at 85% stop before the next model request and require explicit owner approval; at 100% hard stop.',
      'Every build, including recovery and resumed builds, is subject to predictive pre-request reservations, the 70% warning, the 85% owner-approval stop and the 100% hard stop. No issue-specific trial bypass exists.',
      'Never silently increase a cap, top up credits or retry a billable request. The gateway rejects an identical request fingerprint repeated within 15 minutes to suppress automatic transport retries.',
      'Failed, blocked and cancelled builds still report settled actual spend. Missing usage is pending or unknown, never zero.',
      'Plan once, persist and reuse it. Do not re-decompose a resumed child unless requirements or dependencies changed.',
      'Reuse the same versioned policy and project context in Studio, Actions and OpenCode; retrieve only task-relevant knowledge.',
      'Each child needs an objective, explicit file scope, dependencies, deliverable, acceptance criteria, estimate and hard cap.',
      'Stop and post a blocker when scope, source requirements or dependencies conflict; do not guess missing requirements.',
      'All model charges, taxes, reservations, reconciliation and reporting are recorded in INR; no USD ledger or per-issue exception exists.'
    ]
  };
}
