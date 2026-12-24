-- Saved chats move to Studio's own write login. studio_reader, which the builder also holds, loses access to them.
-- Before merging, the owner sets studio_writer's password and gives Vercel STUDIO_WRITER_URL.
grant studio_history_access to studio_writer;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'studio_reader') then
    revoke studio_history_access from studio_reader;
  end if;
end $$;
