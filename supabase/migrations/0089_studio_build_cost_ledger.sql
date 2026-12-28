-- Private, persistent model-cost ledger for Studio build orchestration.
-- Only Studio's dedicated writer login can assume studio_history_access to write these rows.
CREATE TABLE IF NOT EXISTS studio_private.build_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  issue_number integer NOT NULL UNIQUE CHECK (issue_number > 0),
  owner_key text NOT NULL DEFAULT 'studio-owner',
  master_cap_usd numeric(14,8) NOT NULL DEFAULT 0.50 CHECK (master_cap_usd > 0),
  master_spent_usd numeric(14,8) NOT NULL DEFAULT 0 CHECK (master_spent_usd >= 0),
  master_reserved_usd numeric(14,8) NOT NULL DEFAULT 0 CHECK (master_reserved_usd >= 0),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','warning','completed','failed','approval_required','blocked_usage_unknown','over_budget')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS studio_private.build_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  build_run_id uuid NOT NULL REFERENCES studio_private.build_runs(id) ON DELETE CASCADE,
  child_key text NOT NULL,
  child_cap_usd numeric(14,8) NOT NULL DEFAULT 0.25 CHECK (child_cap_usd > 0),
  spent_usd numeric(14,8) NOT NULL DEFAULT 0 CHECK (spent_usd >= 0),
  reserved_usd numeric(14,8) NOT NULL DEFAULT 0 CHECK (reserved_usd >= 0),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','warning','completed','failed','approval_required','blocked_usage_unknown','over_budget')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (build_run_id, child_key)
);

CREATE TABLE IF NOT EXISTS studio_private.build_gateway_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  build_run_id uuid NOT NULL REFERENCES studio_private.build_runs(id) ON DELETE CASCADE,
  task_id uuid NOT NULL REFERENCES studio_private.build_tasks(id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE,
  model text NOT NULL,
  provider_key_hash text,
  provider_key_ciphertext text,
  provider_key_iv text,
  provider_key_tag text,
  workflow_run_id bigint NOT NULL,
  run_attempt integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','completed','failed','expired')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz,
  UNIQUE (workflow_run_id, run_attempt, task_id),
  CHECK ((provider_key_hash IS NULL AND provider_key_ciphertext IS NULL AND provider_key_iv IS NULL AND provider_key_tag IS NULL)
      OR (provider_key_hash IS NOT NULL AND provider_key_ciphertext IS NOT NULL AND provider_key_iv IS NOT NULL AND provider_key_tag IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS studio_build_gateway_sessions_expiry_idx
  ON studio_private.build_gateway_sessions (expires_at) WHERE status='active';

CREATE TABLE IF NOT EXISTS studio_private.build_generations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  build_run_id uuid NOT NULL REFERENCES studio_private.build_runs(id) ON DELETE CASCADE,
  task_id uuid NOT NULL REFERENCES studio_private.build_tasks(id) ON DELETE CASCADE,
  session_id uuid NOT NULL REFERENCES studio_private.build_gateway_sessions(id) ON DELETE CASCADE,
  request_id uuid NOT NULL UNIQUE,
  request_hash text NOT NULL,
  generation_id text,
  model text NOT NULL,
  workflow_run_id bigint,
  run_attempt integer,
  reserved_usd numeric(14,8) NOT NULL CHECK (reserved_usd >= 0),
  actual_usd numeric(14,8) CHECK (actual_usd IS NULL OR actual_usd >= 0),
  status text NOT NULL DEFAULT 'reserved'
    CHECK (status IN ('reserved','settled','usage_unknown','upstream_error')),
  prompt_tokens bigint,
  completion_tokens bigint,
  started_at timestamptz NOT NULL DEFAULT now(),
  settled_at timestamptz,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE UNIQUE INDEX IF NOT EXISTS studio_build_generation_provider_id_idx
  ON studio_private.build_generations (generation_id) WHERE generation_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS studio_build_generations_run_started_idx
  ON studio_private.build_generations (build_run_id, started_at DESC);
CREATE INDEX IF NOT EXISTS studio_build_generations_task_started_idx
  ON studio_private.build_generations (task_id, started_at DESC);

REVOKE ALL ON studio_private.build_runs, studio_private.build_tasks, studio_private.build_gateway_sessions, studio_private.build_generations FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE ON studio_private.build_runs, studio_private.build_tasks, studio_private.build_gateway_sessions, studio_private.build_generations TO studio_history_access;
