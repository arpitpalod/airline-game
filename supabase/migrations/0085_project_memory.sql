-- Project memory, phase 2 (docs/PROJECT-MEMORY.md): storage, versions, sources, audit trail. No game rule changes.
-- Nothing here is in the public API. Writes go only through these functions, by the login studio_writer
-- (its password is set by the owner, never in git). studio_reader, which the builder also holds, may only search.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'studio_writer') then
    create role studio_writer nologin nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
  end if;
end $$;

create schema if not exists memory;
revoke all on schema memory from public;

create table memory.projects (id uuid primary key default gen_random_uuid(), name text not null unique);
insert into memory.projects (name) values ('airline-game');

create table memory.entries (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references memory.projects,
  category text not null check (category in ('business rule', 'architecture', 'technical decision',
    'product decision', 'data knowledge', 'development history', 'known issue')),
  title text not null check (length(title) between 3 and 140),
  status text not null default 'draft' check (status in ('draft', 'approved', 'superseded', 'archived')),
  current_version int not null default 1,
  approved_at timestamptz
);
create table memory.versions (
  entry_id uuid not null references memory.entries,
  version int not null,
  category text not null,
  title text not null,
  body text not null check (length(body) between 3 and 4000),
  why text not null default '' check (length(why) <= 2000),
  status text not null,
  actor text not null check (actor in ('ai', 'owner')),
  at timestamptz not null default now(),
  primary key (entry_id, version)
);
create table memory.relations (
  from_id uuid not null references memory.entries,
  to_id uuid not null references memory.entries,
  kind text not null check (kind in ('depends', 'contradicts', 'supersedes')),
  primary key (from_id, to_id, kind),
  check (from_id <> to_id)
);
create table memory.sources (
  id bigint generated always as identity primary key,
  entry_id uuid not null references memory.entries,
  type text not null check (type in ('chat', 'issue', 'pr', 'doc', 'code')),
  reference text not null check (length(reference) between 1 and 300),
  quote text not null default '' check (length(quote) <= 1000)
);

-- history is never changed, and nothing is deleted
create function memory.keep() returns trigger language plpgsql as $$
begin raise exception 'Project memory is never edited in place or deleted.'; end $$;
create trigger keep before update or delete on memory.versions for each row execute function memory.keep();
create trigger keep before update or delete on memory.sources for each row execute function memory.keep();
create trigger keep before delete on memory.entries for each row execute function memory.keep();

-- refuse what looks like a secret or personal data (patterns miss things)
create function memory.clean(t text) returns text language plpgsql immutable as $$
begin
  if t ~* '(sk-[a-z0-9_-]{16,}|gh[pousr]_[a-z0-9]{20,}|github_pat_[a-z0-9_]{20,}|sb_secret_[a-z0-9_]+|eyj[a-z0-9_-]{20,}\.|postgres(ql)?://[^ ]*:[^ ]*@|password\s*[:=]\s*\S+)'
     or t ~* '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}'
     or t ~ '(\+91[ -]?|\m)[6-9][0-9]{9}\M' then
    raise exception 'This looks like a password, key, email or phone number. It is not saved.';
  end if;
  return btrim(coalesce(t, ''));
end $$;

-- one more version of an entry, as it now stands
create function memory.note(p_id uuid, p_actor text, p_body text default null, p_why text default null) returns void
language plpgsql set search_path = memory, pg_temp as $$
declare e entries; v versions;
begin
  select * into e from entries where id = p_id;
  select * into v from versions where entry_id = p_id order by version desc limit 1;
  insert into versions values (p_id, coalesce(v.version, 0) + 1, e.category, e.title,
    coalesce(p_body, v.body), coalesce(p_why, v.why, ''), e.status, p_actor, now());
  update entries set current_version = coalesce(v.version, 0) + 1 where id = p_id;
end $$;

-- a draft, from the AI or the owner. p_replaces: the approved entry it would supersede.
create function memory.propose(p_category text, p_title text, p_body text, p_why text, p_sources jsonb,
  p_actor text default 'ai', p_replaces uuid default null) returns uuid
language plpgsql security definer set search_path = memory, pg_temp as $$
declare n uuid; s jsonb;
begin
  insert into entries (project_id, category, title)
  select id, p_category, clean(p_title) from projects where name = 'airline-game' returning id into n;
  insert into versions values (n, 1, p_category, clean(p_title), clean(p_body), clean(p_why), 'draft', p_actor, now());
  for s in select * from jsonb_array_elements(coalesce(p_sources, '[]')) loop
    insert into sources (entry_id, type, reference, quote)
    values (n, s->>'type', clean(s->>'reference'), clean(s->>'quote'));
  end loop;
  if p_replaces is not null then
    if not exists (select 1 from entries where id = p_replaces and status = 'approved') then
      raise exception 'Only an approved memory can be superseded.';
    end if;
    insert into relations values (n, p_replaces, 'supersedes');
  end if;
  return n;
end $$;

-- the owner's edit of a draft. An approved memory is changed by a new draft that supersedes it.
create function memory.edit(p_id uuid, p_category text, p_title text, p_body text, p_why text) returns void
language plpgsql security definer set search_path = memory, pg_temp as $$
begin
  update entries set category = p_category, title = clean(p_title) where id = p_id and status = 'draft';
  if not found then raise exception 'Only a draft can be edited.'; end if;
  perform note(p_id, 'owner', clean(p_body), clean(p_why));
end $$;

create function memory.approve(p_id uuid) returns void
language plpgsql security definer set search_path = memory, pg_temp as $$
declare old uuid;
begin
  perform 1 from entries where id = p_id and status = 'draft' for update;
  if not found then raise exception 'Only a draft can be approved.'; end if;
  if not exists (select 1 from sources where entry_id = p_id) then
    raise exception 'It needs a source before it can be approved.';
  end if;
  for old in select to_id from relations where from_id = p_id and kind = 'supersedes' loop
    update entries set status = 'superseded' where id = old and status = 'approved';
    if not found then raise exception 'What it replaces has already changed. Look again.'; end if;
    perform note(old, 'owner');
  end loop;
  update entries set status = 'approved', approved_at = now() where id = p_id;
  perform note(p_id, 'owner');
end $$;

-- reject a draft, or put away an approved or superseded memory
create function memory.archive(p_id uuid) returns void
language plpgsql security definer set search_path = memory, pg_temp as $$
begin
  update entries set status = 'archived' where id = p_id and status <> 'archived';
  if not found then raise exception 'Nothing to archive.'; end if;
  perform note(p_id, 'owner');
end $$;

-- what Studio chat and the builder read: approved only, or also what was once approved
create function memory.search(p_query text default '', p_category text default null, p_history boolean default false)
returns table (id uuid, category text, title text, body text, why text, status text, approved_at timestamptz)
language sql stable security definer set search_path = memory, pg_temp as $$
  with q as (
    select to_tsquery('simple', nullif(string_agg(quote_literal(lexeme), ' | '), '')) t
    from unnest(to_tsvector('english', coalesce(p_query, '')))
  )
  select e.id, e.category, e.title, left(v.body, 800), left(v.why, 800), e.status, e.approved_at
  from entries e
  join versions v on v.entry_id = e.id and v.version = e.current_version
  cross join q
  where e.approved_at is not null and (e.status = 'approved' or p_history)
    and (p_category is null or e.category = p_category)
    and (q.t is null or to_tsvector('english', e.title || ' ' || v.body || ' ' || v.why) @@ q.t)
  order by (e.status = 'approved') desc,
    ts_rank(to_tsvector('english', e.title || ' ' || v.body || ' ' || v.why), q.t) desc nulls last,
    e.approved_at desc
  limit 8
$$;

-- everything, with history and sources: the owner's screen and the export
create function memory.export() returns jsonb
language sql stable security definer set search_path = memory, pg_temp as $$
  select coalesce(jsonb_agg(to_jsonb(e) || jsonb_build_object(
    'versions', (select jsonb_agg(to_jsonb(v) - 'entry_id' order by v.version) from versions v where v.entry_id = e.id),
    'sources', (select coalesce(jsonb_agg(to_jsonb(s) - 'entry_id' order by s.id), '[]') from sources s where s.entry_id = e.id),
    'relations', (select coalesce(jsonb_agg(to_jsonb(r) - 'from_id'), '[]') from relations r where r.from_id = e.id)
  ) order by e.title), '[]') from entries e
$$;

revoke all on all tables in schema memory from public;
revoke all on all functions in schema memory from public;
grant usage on schema memory to studio_writer;
grant execute on function memory.propose(text, text, text, text, jsonb, text, uuid), memory.edit(uuid, text, text, text, text),
  memory.approve(uuid), memory.archive(uuid), memory.search(text, text, boolean), memory.export() to studio_writer;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'studio_reader') then
    grant usage on schema memory to studio_reader;
    grant execute on function memory.search(text, text, boolean) to studio_reader;
  end if;
end $$;
