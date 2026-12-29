# Build Orchestration and Cost Governance

**Status:** version 1; shared contract and server-side OpenRouter metering gateway implemented for GitHub Actions OpenCode builds.  
**Currency:** USD.  
**Defaults:** $0.25 hard cap per child task; $0.50 hard cap per master build.

## Purpose

Make every Studio build predictable, reviewable and cost-bounded. The same versioned contract is consumed by Studio-side planning, GitHub Actions and the OpenCode coding agent. These components must not invent separate interpretations of scope, budgets, task completion or approvals.

## Budget hierarchy

- A master build is the owner-approved overall request. Its hard cap is **$0.50**, inclusive of planning, decomposition, all child tasks, implementation, tests, recovery and retries.
- Each child task has its own **$0.25** hard cap. Unused child budget is not transferable to another child without explicit owner approval.
- The sum of child estimates must fit both the master estimate and the $0.50 master cap.
- Increasing either cap requires explicit owner approval. No automatic top-up, silent extension or automatic billable retry.
- Warn at 70%; stop before the next model request at 85% and require approval; hard stop at 100%.

## Master/child task contract

Every child records: stable ID, objective, explicit allowed file paths, dependencies, expected deliverable, acceptance criteria, estimated USD cost, actual USD cost, selected model, status, checkpoints and provider generation IDs where available.

Dependencies form a directed acyclic graph. A child cannot start until its dependencies are complete. Each child is executed and validated independently. A blocker stops the affected child and prevents dependent children from starting. Do not repeatedly re-plan a resumed child when the approved requirements and dependency graph have not changed.

## Checkpoints

1. plan_approved — task decomposition, scope, estimates and caps approved.
2. scope_verified — actual source and permitted file scope inspected; conflicts resolved.
3. implementation_complete — implementation committed locally.
4. tests_complete — relevant checks run and results recorded.
5. pull_request_ready — one reviewable PR exists; never merge it automatically.

Progress messages must state the current child, completed checkpoint, remaining budget and blocker. A long task should produce checkpoint output rather than a single opaque run.

## Cost accounting

OpenRouter response usage is the preferred source for settled request cost. Preserve model ID, request/generation ID, prompt/completion/reasoning/cached token counts, actual USD cost, timestamps and outcome. Where usage is absent or delayed, show pending or unknown, never $0.00. Reconcile generation IDs against OpenRouter generation records when needed. Failed and blocked requests still count when billable.

A token-only estimate is not actual spend. Estimated cost must be labelled as an estimate and actual cost must be sourced from provider usage. GitHub Actions runner minutes are tracked separately from model spend.

## Runtime enforcement requirement

Prompt instructions alone are not a hard cap. The GitHub Actions OpenCode workflow now routes requests through a server-side Vercel OpenRouter-compatible gateway. OpenCode receives only a short-lived, build-scoped token; it never receives an OpenRouter provider credential or the signing/management secrets. Vercel creates a temporary OpenRouter provider key capped at **$0.25** for the child session, encrypts it at rest in Supabase, and invalidates the session/erases the encrypted copy when the workflow ends; the provider key expires automatically after two hours. The gateway reserves against the private, issue-level Supabase ledger capped at **$0.50** before forwarding, serializes model requests per build, pins the selected model, disables provider fallbacks, clamps output tokens using published model pricing, and reconciles actual cost using OpenRouter usage/generation metadata. The issue-level ledger persists across workflow retries. The ledger persists across workflow retries for the same build issue. Unknown pricing or usage fails closed; an unsettled reservation is retained and blocks further requests.

Temporary one-build trial (owner-authorised): Issue #174 bypasses predictive token-cost reservations and the 85% pre-request approval stop so a real build can run through implementation and validation. This exception is issue-scoped; all other issues retain normal predictive reservation and 85% enforcement. The temporary OpenRouter provider key still has a $0.25 child limit, actual generation costs continue to be reconciled into Supabase, unknown usage still blocks further calls, and only one model request may be in flight. The trial does not increase the $0.25 child or $0.50 master caps. Remove the Issue #174 exception immediately after the trial; do not use Fix It again without the owner's approval.

The gateway applies to OpenCode Build tasks only. Normal Studio chat inference before a build is created is billed separately and is not included in the $0.25/$0.50 build budgets. Stage 3 must run the dedicated build decomposition/planning request through this same gateway so that planning, child execution, validation and recovery all count against the master budget. Vercel Production must have `STUDIO_BUILD_SIGNING_KEY`, `OPENROUTER_MANAGEMENT_KEY`, and the existing `STUDIO_WRITER_URL`; GitHub Actions must have the same `STUDIO_BUILD_SIGNING_KEY` secret. The signing secret is used only by trusted workflow setup/cleanup steps and is never passed to OpenCode. The 85% threshold stops new requests and requires owner approval; an already in-flight provider request may finish before its actual charge is reconciled. Therefore the ledger reports actual settled spend separately from reservations and never presents pending usage as zero.

## Reuse and context efficiency

- Keep policy, validation, budget-state calculations and schemas in shared, dependency-light modules.
- Studio, Actions and OpenCode consume the same module/versioned contract.
- Prepare task-specific project context once and persist/reuse it across child steps. Cache by base commit and dictionary version.
- Reuse the existing project map, project search, database catalogue and business dictionary. Do not regenerate the dictionary or rediscover the repository for each child.
- Give OpenCode only the approved plan, relevant context, current child, remaining budgets and checkpoints; do not inject the entire chat history or entire schema by default.
- Use the lowest-cost model that passes the task's quality gate. Do not silently fall back to a more expensive model.

## Required implementation stages

1. Shared contract and plan validation — versioned policy, plan schema, dependency validation and common context. This PR establishes this foundation.
2. Metering and hard-stop gateway — intercept all OpenCode model requests, reserve before forwarding, capture settled OpenRouter usage, serialize concurrent reservations and persist a per-run ledger.
3. Master/child orchestration — plan approval, dependency scheduling, one child at a time, checkpoints, resumability and no automatic continuation after a blocker.
4. Studio cost UX — estimated/actual spend per master and child, model, progress, checkpoints, pending reconciliation and links to workflow/generation records.

Each stage must be independently tested. Do not activate a partial implementation that displays a hard cap without enforcing it.

## Acceptance criteria

- Every build shows estimated and actual model spend, including failed/blocked attempts.
- The $0.25 child and $0.50 master caps are enforced outside the model, including parallel requests and retries.
- A child cannot start without a valid approved plan and budget reservation.
- A master cannot exceed the aggregate child budget.
- No dependent child starts after a blocker.
- Every child has a deliverable and acceptance criteria.
- OpenRouter usage is reconciled by request/generation ID; unsettled cost is not shown as zero.
- Shared policy/context logic is reused by Studio and OpenCode.
- Existing Build It, Go Live, migration review and rollback workflows remain intact.


### Per-request output ceiling and definitive provider rejections
- The server-side gateway enforces a maximum of 16,384 output tokens per request for every build, regardless of OpenCode or provider model metadata. A request asking for more is clamped before forwarding; this does not change the per-child or per-master dollar caps.
- A provider HTTP 402 is treated as a confirmed zero-cost rejection only when its response explicitly indicates insufficient credits/output affordability and contains neither a generation ID nor settled usage. The gateway records the provider status/message and releases that request's reservation.
- Timeouts, connection failures, ambiguous 4xx/5xx responses, and any response with a generation ID remain usage-unknown unless actual usage is reconciled; they are never assumed free.
- Gateway diagnostics record requested versus forwarded output-token limits, model, trial status and definitive rejection status without logging prompts or credentials.
