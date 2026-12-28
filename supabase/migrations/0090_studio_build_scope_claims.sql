-- Atomic scope claims for independent master builds.
CREATE TABLE IF NOT EXISTS studio_private.build_scope_claims (
  master_issue_number integer PRIMARY KEY CHECK (master_issue_number > 0),
  files text[] NOT NULL DEFAULT '{}',
  database_scope boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','completed','released')),
  claimed_at timestamptz NOT NULL DEFAULT now(),
  released_at timestamptz
);
CREATE INDEX IF NOT EXISTS studio_build_scope_claims_active_idx ON studio_private.build_scope_claims (status, claimed_at DESC);
REVOKE ALL ON studio_private.build_scope_claims FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON studio_private.build_scope_claims TO studio_history_access;
