# Engineering Standards

These are the repository-wide engineering rules for every Studio build. They are supplied centrally to Studio planning and the OpenCode implementation agent. Feature requests should describe the desired feature, not repeat this document.

## Understand before changing
- Treat this repository as an existing production game, not a greenfield project.
- Before proposing or implementing a change, inspect the relevant specification, actual source, existing UI/components, business logic, database schema or migrations when relevant, and tests.
- Verify the current implementation. Do not assume documentation is complete or that a feature is missing.
- Trace affected call paths and dependencies; reuse established patterns and components. Do not duplicate existing functionality.
- If documentation, source code and live schema disagree, identify the discrepancy and its evidence.

## Documentation and knowledge maintenance
- **DOC-CANONICAL-001 — Documentation reuse and deduplication:** This section is the single canonical policy for repository documentation and knowledge maintenance. Search the complete relevant document catalogue, project-memory entries, code/specification sources and prior investigation registry by subject, aliases, stable identifiers, source paths and relevant sections; inspect matches in context. Prefer updating the existing canonical document, section, task or knowledge entry in place, preserving stable identity and merging provenance. Create a new concept only when no semantically equivalent entry exists; a new source, investigation, agent or paraphrase is not sufficient. Resolve uncertain matches before writing. Cross-reference this policy by ID instead of copying it into other instructions or documents.
- Retain artifact-specific revision history and provenance where required; do not create parallel records merely to preserve another copy of the same information.
- Keep canonical artifacts machine-first: explicit schema/version, stable IDs, typed fields, provenance, source version, verification state, timestamps and relationships. Human-readable summaries are secondary projections.

## Requirements and decisions
- Implement the owner's stated outcome and acceptance criteria; do not invent product behaviour, business rules, formulas, prices, revenue assumptions or data definitions.
- Make technical implementation choices within the approved scope. Ask for an owner decision when a product/business decision, material ambiguity or conflicting requirement changes the outcome.
- Do not silently expand scope, add unrelated features, or perform broad refactors as incidental cleanup.
- If the root cause of a reported defect cannot be verified, do not make a speculative fix. State what evidence is missing.

## Scope control
- Treat the approved build-card file list as the permitted change boundary.
- Change only permitted files. If the necessary implementation requires additional files or a different scope, stop and request approval rather than silently expanding it.
- Do not change database schema, migrations, live data, credentials, secrets, hosting configuration or external services unless the approved task explicitly authorizes that work.
- Never write directly to the live database. Database changes must use reviewed migration files and the repository's established migration workflow.

## Implementation quality
- Follow the existing architecture, conventions, dependency choices and user experience patterns.
- Prefer the smallest complete change that satisfies the requirements; avoid unnecessary abstractions and dependencies.
- Handle relevant validation, loading, empty, error and failure states. Preserve responsive behaviour and accessibility for user-facing changes.
- Preserve existing contracts and backward compatibility unless the approved requirements explicitly call for a change.
- Never weaken, delete, skip or rewrite tests merely to make a build pass.

## Verification and delivery
- Add or update focused tests for changed behaviour and run the smallest relevant existing checks, plus broader checks when the change warrants them.
- Inspect the final diff for unintended files, scope expansion, secrets, generated noise and regressions.
- Report what changed, what was tested, the actual results and anything not verified. Distinguish test evidence from assumptions.
- Do not claim a fix, test, deployment or runtime behaviour is verified unless it was actually checked.

## Blockers
- Stop rather than guess when requirements conflict, an owner decision is required, the permitted scope is insufficient, or a critical dependency is unavailable.
- Explain the precise blocker and the specific decision or access needed. Do not commit a partial implementation that could misrepresent completion.
