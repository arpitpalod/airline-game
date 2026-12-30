-- Durable idempotency for Studio Chat inference requests.
-- A retry with the same request_id replays a completed response or reports
-- an in-flight/uncertain request; it never starts duplicate model work.
-- The request_id is the UUID of the user message already saved in this conversation.
-- Stale processing rows are marked uncertain, never reclaimed for another inference.
CREATE TABLE IF NOT EXISTS studio_private.chat_requests (
  request_id uuid PRIMARY KEY,
  conversation_id uuid NOT NULL REFERENCES studio_private.conversations(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'processing'
    CHECK (status IN ('processing', 'completed', 'uncertain')),
  response jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz,
  CHECK ((status = 'completed') = (response IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS studio_chat_requests_status_created_idx
  ON studio_private.chat_requests (status, created_at);
CREATE INDEX IF NOT EXISTS studio_chat_requests_conversation_created_idx
  ON studio_private.chat_requests (conversation_id, created_at DESC);

REVOKE ALL ON studio_private.chat_requests FROM PUBLIC;
-- The application can reach this table only through the dedicated Studio history role.
GRANT SELECT, INSERT, UPDATE, DELETE ON studio_private.chat_requests TO studio_history_access;
