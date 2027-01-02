# Studio investigation tasks

The chat architect selects a capability, not a named specialist. The capability
registry in `studio/lib/investigation-tasks.js` maps each capability to a
read-only tool allowlist and an investigator prompt. Runtime inspection remains
opt-in. Database and repository access retain their existing boundaries.

Each task has a stable ID, capability and focused question. The orchestration
checkpoint records running, completed, partial or blocked tasks and bounded
source references. A task marked completed is a specialist's reported outcome,
not independent proof of its claims. Findings are stored as unverified leads.
Planning and card proposals are blocked while a recorded task is incomplete.
A task may be retried with the same identity; its question and capability
cannot be changed under that ID.

Prior completed and partial task findings are retrieved from the owner's recent
chat-request checkpoints by keyword overlap across capabilities. They are supplied
to the next investigator as historical, unverified leads. Only documentation-capability
tasks may turn findings into reusable knowledge drafts after the full documentation sweep. Recheck current
sources before relying on them. This is a bounded, automatically accumulated
working knowledge index, not a canonical rule registry or an approved memory
entry. No raw tool output or chat transcript is indexed by this retrieval.

## Limits and next steps

The existing four-task request limit and five-pass investigator limit remain.
A later request can reuse notes, but does not automatically resume the old
execution. There is no automatic modification of repository documentation,
project memory, or the game specification. A future phase should add
source-version invalidation, structured evidence requirements and explicit
execution resume.

## Canonical knowledge registry contract

The task checkpoint's `knowledge_entries` array is the machine-first working registry. Documentation-capability tasks may create or revise its entries under DOC-CANONICAL-001; other capabilities contribute source-backed findings. It is distinct from the approved `memory` schema and cannot approve or overwrite project memory.

```json
{
  "schema_version": 1,
  "max_entries": 24,
  "overflow_policy": "retain_findings_in_task_and_rederive_on_retrieval",
  "identity": {
    "entry_id": "knowledge-<sha256-prefix>",
    "knowledge_key": "concept:<canonical-concept-key> | claim:<normalised-claim>",
    "concept_key": "<stable-concept-identifier>"
  },
  "fields": {
    "capability": "primary capability",
    "capabilities": ["documentation|repository|database|delivery|runtime"],
    "title": "string",
    "body": "string",
    "source_refs": ["string"],
    "task_ids": ["string"],
    "created_at": "ISO-8601|null",
    "updated_at": "ISO-8601|null",
    "status": "draft_unverified",
    "reported_status": "verified|inferred|conflicting|unverified",
    "revision": 1,
    "revision_history": [
      {"revision": 1, "body": "string", "source_refs": ["string"], "task_id": "string"}
    ]
  },
  "write_policy": {
    "search_before_create": true,
    "match_order": ["entry_id", "concept_key", "knowledge_key", "normalised_claim"],
    "existing_match": "update_in_place",
    "source_match": "merge_source_refs",
    "changed_body": "append_revision_same_entry",
    "new_entry": "only_for_genuinely_new_concept"
  }
}
```

Apply DOC-CANONICAL-001 to all knowledge writes. This registry's specific write contract preserves `entry_id`/`concept_key`, merges source and task provenance, and appends a revision when the body changes.

## Draft knowledge extraction

Completed and partial task findings feed the top-level, bounded `knowledge_entries` registry. Task findings remain the recoverable source; derived candidates are not duplicated inside each task record. Registry overflow does not block investigation: omitted candidates can be re-derived from task findings during retrieval. Entries remain `draft_unverified`, not approved memory, verified documentation, or proof of source contents. No automatic write to the repository or approved memory occurs. Source-version verification is still required before these drafts can be treated as verified knowledge.

## Chat-card experiment (experimental)

The Chat strategy selector selects workflow, generalists or artifact per request. All use the existing read-only tool gateway, provider adapters, evidence ledger, question UI, plan/card validators, card renderer and owner-controlled backlog handoff. Apply DOC-CANONICAL-001 to all reusable resources.

- workflow: existing manager loop with ordered investigation, plan validation and structured card proposal.
- generalists: the manager delegates focused objectives to interchangeable general-purpose workers using the shared read-only tool set (runtime access remains gated). Workers receive completed current-request findings and prior leads; the manager synthesises and validates the plan. Workers are invoked per delegated task, not a persistent parallel swarm.
- artifact: the manager produces a validated plan artifact; the Studio deterministically maps its children into cards and validates the handoff. This is request-local, not durable cross-request checkpoint/resume.

The response shows strategy, elapsed time, completed model passes, reported INR cost and card count. Unknown usage must not be treated as a confirmed zero. These are per-request observations, not a controlled benchmark. Use identical prompts and model settings when comparing; prior conversation, cache and provider variability can affect results. No card is added to the backlog without the owner's explicit action.
