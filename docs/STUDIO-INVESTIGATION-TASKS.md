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
owner-approved memory, or the game specification. Existing project memory
approval rules remain in force. A future phase should add source-version
invalidation, structured evidence requirements, explicit resume and draft
knowledge review before promoting reusable notes into approved documentation.

## Canonical knowledge registry contract

The task checkpoint's `knowledge_entries` array is the machine-first working registry. Only documentation-capability tasks may create or revise its entries after exhaustive documentation and memory search; other capabilities contribute source-backed findings. It is distinct from the approved `memory` schema and cannot approve or overwrite project memory.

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
    "new_entry": "only_for_genuinely_new_concept",
    "approved_memory": "immutable_to_ai"
  }
}
```

Before any knowledge write, search the relevant document catalogue, project-memory entries, source files, and prior task knowledge. Inspect candidate matches in context. Reuse the existing `entry_id` or `concept_key`; do not mint a new identity for a paraphrase or a new source. When a source adds support, merge its reference. When the claim changes, append a revision to the same draft entry. If an approved memory item needs changing, create a linked revision draft using `supersedes`; never mutate the approved item.

## Draft knowledge extraction

Completed and partial task findings feed the top-level, bounded `knowledge_entries` registry. Task findings remain the recoverable source; derived candidates are not duplicated inside each task record. Registry overflow does not block investigation: omitted candidates can be re-derived from task findings during retrieval. Entries remain `draft_unverified`, not approved memory, verified documentation, or proof of source contents. No automatic write to the repository or approved memory occurs. A review/promotion UI and source-version verification are still required before these drafts can become approved memory.
