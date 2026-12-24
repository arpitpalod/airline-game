# Project memory: design (phase 1 approved 24 Dec 2026; phase 2 = migration 0085)

Keeps decisions and the reasons for them, so Studio and the builder need not be told twice.
Code, database schema and `docs/SPEC.md` stay the authority for their own subjects. Where memory disagrees with them, both are shown to the owner.

## Data (schema `memory`, outside the public API)

| Table | Holds | Main columns |
|---|---|---|
| projects | one row per project | id, name |
| entries | one memory | id, project_id, category, title, status, current_version |
| versions | every change ever made, never edited | entry_id, version, body, why, status, actor, at |
| relations | links between memories | from_id, to_id, kind: depends / contradicts / supersedes |
| sources | where it came from | entry_id, type: chat / issue / pr / doc / code, reference, quote |

Categories: business rule, architecture, technical decision, product decision, data knowledge, development history, known issue.

"Supersedes" lives only in `relations`, so it is not stored twice.

## Status

draft -> approved -> superseded or archived. A draft may also be rejected (archived).
- AI can only create drafts. Only the owner's tap approves.
- An approved entry is never edited by AI. A change is a new draft that supersedes it.
- Approving the new one marks the old one superseded, in the same step.
- An entry cannot be approved without a source.
- Nothing is deleted.

## Who can do what

| Actor | Can | Cannot |
|---|---|---|
| Studio chat | search approved (history on request), propose a draft | approve |
| Owner, in Studio | create, approve, edit, reject, archive, export | delete |
| Builder (OpenCode) | read approved entries, picked for the card | write, read drafts |

- New database login `studio_writer`: may run the memory functions only, no table access. Its password is set by the owner in Supabase, never committed or pasted in chat. Its connection string goes to Vercel only, never to GitHub Actions.
- `studio_reader` gets no write rights and no direct table access; it reads through a function.
- The builder never receives the writer login.
- AI proposals and owner approvals use separate functions; the approve function is called only by the Studio's approve button, not offered to any model as a tool.

## Retrieval
Postgres full-text search plus category filter; at most 8 entries, each cut to about 800 characters. Embeddings only if this proves too weak.

## Threats

| Threat | Guard | Left over |
|---|---|---|
| Private memory shows up in the public repo, a card, a pull request or a build log | the builder is told not to quote memory; its context file is not printed. The owner chose no per-memory switch (24 Dec) | a model can still quote it |
| Memory text is sent to model companies | only relevant approved entries are sent | they do see those |
| A chat or a row tries to give the AI orders | memory is passed as data; only the owner approves | |
| Secrets or personal data saved | refused on save by pattern (keys, passwords, emails, phone numbers) | patterns miss things |
| Memory lost (free database plan has no automatic backups) | export button in phase 3 | only as fresh as the last export |
| Studio link leaks, a stranger approves | same lock as the rest of Studio | one link guards everything |
| Builder writes straight to main, which changes the live database | protect main: pull request and checks required | to be set by the owner |

## Phases (one pull request each)
1. This design.
2. Tables, functions, roles, history, checks.
3. Screen: create, approve, search, export.
4. AI proposals.
5. One retrieval path for Studio and builder.
6. Ranking, conflicts, superseding suggestions.
7. Quality checks and upkeep.

## Accepted when (phase 2)
- A draft cannot be approved without a source.
- Superseding keeps both, and search returns only the new one.
- No login can edit or delete a version.
- `studio_writer` cannot read or write a table directly; `studio_reader` cannot write.
- Player-facing keys cannot reach the schema.
