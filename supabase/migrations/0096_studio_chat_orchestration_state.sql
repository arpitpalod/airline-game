-- Persist a bounded, versioned orchestration event history per Chat request.
-- This supplements the idempotent final response; it does not permit replaying inference.
ALTER TABLE studio_private.chat_requests
  ADD COLUMN IF NOT EXISTS orchestration_state jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE studio_private.chat_requests
  DROP CONSTRAINT IF EXISTS studio_chat_requests_orchestration_state_object;
ALTER TABLE studio_private.chat_requests
  ADD CONSTRAINT studio_chat_requests_orchestration_state_object
  CHECK (jsonb_typeof(orchestration_state) = 'object');
