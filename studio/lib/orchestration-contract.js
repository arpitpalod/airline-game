export const ORCHESTRATION_SCHEMA_VERSION = 1;

export const ORCHESTRATION_PASSES = Object.freeze([
  'intake', 'questionnaire', 'specialist_investigation', 'evidence_consolidation',
  'planning', 'plan_validation', 'card_creation', 'card_validation',
  'owner_handoff', 'response'
]);

const STATUSES = new Set(['active', 'awaiting_input', 'awaiting_owner', 'completed', 'failed', 'blocked']);
const EVENTS = new Set([
  'started', 'model_pass_started', 'tool_dispatched', 'tool_returned',
  'completed', 'validated', 'rejected', 'awaiting_answer', 'awaiting_approval',
  'recovered', 'failed', 'blocked'
]);

const NEXT = Object.freeze({
  intake: new Set(['questionnaire', 'specialist_investigation', 'evidence_consolidation', 'planning', 'plan_validation', 'card_creation', 'response']),
  questionnaire: new Set(['response']),
  specialist_investigation: new Set(['specialist_investigation', 'evidence_consolidation', 'planning', 'questionnaire', 'card_creation', 'response']),
  evidence_consolidation: new Set(['specialist_investigation', 'planning', 'questionnaire', 'card_creation', 'response']),
  planning: new Set(['specialist_investigation', 'evidence_consolidation', 'questionnaire', 'plan_validation', 'card_creation', 'response']),
  plan_validation: new Set(['planning', 'specialist_investigation', 'evidence_consolidation', 'card_creation', 'response', 'blocked']),
  card_creation: new Set(['card_validation', 'response', 'blocked']),
  card_validation: new Set(['card_creation', 'owner_handoff', 'response', 'blocked']),
  owner_handoff: new Set(['completed']),
  response: new Set(['completed'])
});

const isId = value => typeof value === 'string'
  && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);

export function createOrchestrationState({ requestId, conversationId, at = new Date().toISOString() }) {
  if (!isId(requestId) || !isId(conversationId)) throw new Error('Orchestration requires valid request and conversation UUIDs.');
  return {
    schema_version: ORCHESTRATION_SCHEMA_VERSION,
    request_id: requestId,
    conversation_id: conversationId,
    sequence: 0,
    current_pass: null,
    status: 'active',
    plan_validated: false,
    cards_validated: false,
    events: [],
    updated_at: at
  };
}

export function transitionOrchestration(state, input) {
  if (!state || state.schema_version !== ORCHESTRATION_SCHEMA_VERSION
    || !isId(state.request_id) || !isId(state.conversation_id)
    || !Number.isSafeInteger(state.sequence) || state.sequence < 0
    || (state.sequence === 0 && (state.current_pass !== null || state.status !== 'active' || state.events?.length !== 0))
    || (state.sequence > 0 && !validateOrchestrationState(state))) {
    throw new Error('Invalid orchestration state envelope.');
  }
  const pass = input?.pass;
  const event = input?.event;
  const status = input?.status || 'active';
  if (!ORCHESTRATION_PASSES.includes(pass)) throw new Error('Unknown orchestration pass: ' + String(pass));
  if (!EVENTS.has(event)) throw new Error('Unknown orchestration event: ' + String(event));
  if (!STATUSES.has(status)) throw new Error('Unknown orchestration status: ' + String(status));
  if (['completed', 'failed', 'blocked'].includes(state.status)) throw new Error('A terminal orchestration state cannot transition again.');
  if (state.current_pass !== pass) {
    if (state.current_pass === null) {
      if (pass !== 'intake' || event !== 'started') throw new Error('Every orchestration must begin with intake.');
    } else if (!NEXT[state.current_pass]?.has(pass)) {
      throw new Error('Invalid orchestration handoff: ' + state.current_pass + ' → ' + pass + '.');
    }
  }
  if (pass === 'questionnaire' && status === 'awaiting_input' && event !== 'awaiting_answer') {
    throw new Error('A questionnaire must explicitly yield for owner input.');
  }
  if (pass === 'plan_validation' && event === 'validated' && input.validation?.plan_validated !== true) {
    throw new Error('A plan cannot be marked validated without a successful validator result.');
  }
  if (pass === 'card_creation' && state.plan_validated !== true
    && input.validation?.single_card !== true) {
    throw new Error('Card creation requires a validated plan or an explicitly single-card request.');
  }
  if (pass === 'card_validation' && state.current_pass !== 'card_creation') {
    throw new Error('Card validation must follow card creation.');
  }
  if (pass === 'owner_handoff' && (state.current_pass !== 'card_validation' || state.cards_validated !== true)) {
    throw new Error('Owner handoff requires a validated card proposal.');
  }
  if (status === 'awaiting_owner' && pass !== 'owner_handoff') throw new Error('Only owner_handoff may await owner approval.');
  if (status === 'awaiting_input' && pass !== 'questionnaire') throw new Error('Only questionnaire may await owner input.');
  if (status === 'completed' && pass !== 'response' && pass !== 'owner_handoff') {
    throw new Error('Completion must follow a response or owner handoff.');
  }
  const validation = input.validation && typeof input.validation === 'object' ? input.validation : {};
  const next = {
    ...state,
    sequence: state.sequence + 1,
    current_pass: pass,
    status,
    plan_validated: state.plan_validated || validation.plan_validated === true,
    cards_validated: state.cards_validated || validation.cards_validated === true,
    updated_at: input.at || new Date().toISOString()
  };
  const envelope = {
    schema_version: ORCHESTRATION_SCHEMA_VERSION,
    request_id: state.request_id,
    conversation_id: state.conversation_id,
    sequence: next.sequence,
    transition: event,
    from_pass: state.current_pass,
    to_pass: pass,
    status,
    artifact_ref: typeof input.artifact_ref === 'string' ? input.artifact_ref.slice(0, 200) : null,
    validation: {
      plan_validated: validation.plan_validated === true,
      cards_validated: validation.cards_validated === true,
      single_card: validation.single_card === true
    },
    occurred_at: next.updated_at
  };
  next.events = [...(Array.isArray(state.events) ? state.events : []), envelope].slice(-100);
  next.last_transition = envelope;
  return next;
}

export function validateOrchestrationState(state) {
  if (!state || state.schema_version !== ORCHESTRATION_SCHEMA_VERSION
    || !isId(state.request_id) || !isId(state.conversation_id)
    || !Number.isSafeInteger(state.sequence) || state.sequence < 1
    || !ORCHESTRATION_PASSES.includes(state.current_pass)
    || !STATUSES.has(state.status) || !Array.isArray(state.events)
    || state.events.length > 100 || state.events.length !== Math.min(state.sequence, 100)
    || typeof state.plan_validated !== 'boolean' || typeof state.cards_validated !== 'boolean') return false;
  const firstSequence = state.sequence - state.events.length + 1;
  for (let index = 0; index < state.events.length; index++) {
    const event = state.events[index];
    if (!event || event.schema_version !== ORCHESTRATION_SCHEMA_VERSION
      || event.request_id !== state.request_id || event.conversation_id !== state.conversation_id
      || event.sequence !== firstSequence + index
      || !EVENTS.has(event.transition) || !ORCHESTRATION_PASSES.includes(event.to_pass)
      || (event.from_pass !== null && !ORCHESTRATION_PASSES.includes(event.from_pass))
      || !STATUSES.has(event.status) || typeof event.occurred_at !== 'string'
      || !event.validation || typeof event.validation !== 'object') return false;
  }
  const last = state.events.at(-1);
  return !!last && last.sequence === state.sequence
    && last.to_pass === state.current_pass && last.status === state.status
    && state.last_transition?.sequence === last.sequence;
}
