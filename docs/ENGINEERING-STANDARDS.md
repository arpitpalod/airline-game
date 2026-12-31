# Engineering Standards

These are the repository-wide engineering rules for every Studio build. They are supplied centrally to Studio planning and the OpenCode implementation agent. Feature requests should describe the desired feature, not repeat this document.

## Understand before changing
- Treat this repository as an existing production game, not a greenfield project.
- Before proposing or implementing a change, inspect the relevant specification, actual source, existing UI/components, business logic, database schema or migrations when relevant, and tests.
- Verify the current implementation. Do not assume documentation is complete or that a feature is missing.
- Trace affected call paths and dependencies; reuse established patterns and components. Do not duplicate existing functionality.
- If documentation, source code and live schema disagree, identify the discrepancy and its evidence.

## Documentation and knowledge maintenance
- Search the existing canonical documentation, project-memory entries, code/specification sources and prior investigation registry for the same concept before creating or appending an entry. Search by subject, aliases, stable identifier, source path and relevant section; inspect the matching entry, not just search snippets.
- Prefer update-in-place. Reuse the existing document, section, task, evidence record or draft-memory entry and preserve its stable identifier. Add new information to the existing record, merge additional provenance/source references, and retain an append-only revision history where the artifact contract requires history.
- Create a new entry only when the concept is genuinely new or the existing artifact's identity is materially different. Similar wording, a new investigation, a new agent, or a new source is not by itself a reason to create another entry.
- For uncertain semantic matches, record the candidate match and resolve identity before writing; do not create a duplicate merely because exact text differs.
- Keep canonical artifacts machine-first: explicit schema/version, stable IDs, typed fields, provenance, source version, verification state, timestamps and relationships. Human-readable summaries are secondary projections.
- Preserve the project-memory approval boundary: AI may update draft entries through versioned changes, but must never mutate approved entries. Propose a revision draft linked by `supersedes`; owner approval remains the only promotion path.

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
