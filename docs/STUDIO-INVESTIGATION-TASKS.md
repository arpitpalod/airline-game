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

Prior completed and partial task notes are retrieved from the owner's recent
chat-request checkpoints by capability and keyword overlap. They are supplied
to the next investigator as historical, unverified leads. Recheck current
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

## Draft knowledge extraction

Completed and partial tasks also checkpoint deduplicated, source-referenced
knowledge candidates with status `draft_unverified`. These are not approved
memory, verified documentation, or proof of source contents. They are retained
with the task and can be rediscovered as leads. No automatic write to the
repository or approved memory occurs. A review/promotion UI and source-version
verification are still required before these drafts can become approved memory.
