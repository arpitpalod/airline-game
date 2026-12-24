-- Reuse the existing Studio database login for private conversation history.
-- studio_reader retains its existing privileges on public/game objects.
-- Membership permits SET ROLE only to the dedicated history role created in 0083.
GRANT studio_history_access TO studio_reader;
