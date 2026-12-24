-- Private, durable conversation storage for the owner-facing Studio.
-- The login credential is provisioned separately; it is deliberately not stored in git.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'studio_history_access') THEN
    CREATE ROLE studio_history_access
      NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
  END IF;
END
$$;

CREATE SCHEMA IF NOT EXISTS studio_private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA studio_private FROM PUBLIC;
GRANT USAGE ON SCHEMA studio_private TO studio_history_access;

-- Reuse the existing Studio database login. It can assume this role only for
-- the private history schema; its existing public/game-table grants are unchanged.
GRANT studio_history_access TO studio_reader;

CREATE TABLE IF NOT EXISTS studio_private.conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_key text NOT NULL DEFAULT 'studio-owner',
  title text NOT NULL DEFAULT 'New chat',
  model text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  archived_at timestamptz
);

CREATE TABLE IF NOT EXISTS studio_private.messages (
  seq bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES studio_private.conversations(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('user', 'assistant')),
  content text NOT NULL,
  model text,
  cost numeric(14,8) NOT NULL DEFAULT 0 CHECK (cost >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS studio_conversations_owner_updated_idx
  ON studio_private.conversations (owner_key, updated_at DESC)
  WHERE archived_at IS NULL;
CREATE INDEX IF NOT EXISTS studio_messages_conversation_seq_idx
  ON studio_private.messages (conversation_id, seq);

REVOKE ALL ON ALL TABLES IN SCHEMA studio_private FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA studio_private FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA studio_private TO studio_history_access;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA studio_private TO studio_history_access;

-- Future objects in this private schema stay private unless deliberately granted.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA studio_private
  REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA studio_private
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO studio_history_access;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA studio_private
  GRANT USAGE, SELECT ON SEQUENCES TO studio_history_access;
