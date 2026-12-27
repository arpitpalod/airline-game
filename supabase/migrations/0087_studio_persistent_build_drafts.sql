-- Durable, owner-private build proposals attached to their originating chat.
CREATE TABLE IF NOT EXISTS studio_private.build_drafts (
  id uuid PRIMARY KEY,
  conversation_id uuid NOT NULL REFERENCES studio_private.conversations(id) ON DELETE CASCADE,
  source_message_id uuid NOT NULL REFERENCES studio_private.messages(id) ON DELETE CASCADE,
  payload jsonb NOT NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'adding', 'added')),
  github_issue_number integer,
  created_at timestamptz NOT NULL DEFAULT now(),
  added_at timestamptz,\n  attempted_at timestamptz,
  UNIQUE (id, conversation_id)
);
CREATE INDEX IF NOT EXISTS studio_build_drafts_conversation_idx
  ON studio_private.build_drafts (conversation_id, created_at);
REVOKE ALL ON studio_private.build_drafts FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON studio_private.build_drafts TO studio_history_access;
