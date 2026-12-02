-- Migration 0050: the consultant's whole conversation with Claude is kept, for admins (spec 14.25, 2 Dec 2026).
--
-- No rule changes. consultant_reports keeps only the checked report; until now what Claude was shown, what it wrote between
-- look-ups, its unchecked report and the API's answers were thrown away. The edge function (version 3) now saves a trace
-- after every turn, so a report that dies part-way still shows how far it got:
--   fn_version, model, playbook version, max_turns, started_at, the opening message,
--   turns: for each, when it started, whether submit_report was forced, every API attempt (status, ms, error type and
--          message), the message id, stop_reason, usage and Claude's content blocks exactly as returned (its text, its
--          look-up calls, and its raw submit_report before the check), then each look-up's name, input, ms, error, full
--          length and the result exactly as sent (cut at 40,000 characters, marked),
--   end: ok, seconds, and the error if it failed.
-- The system prompt (the playbook, by version) and the tools (by fn_version) are not repeated, so each request can be rebuilt.
-- Never in it: the API key or any header. Admins read traces; players do not (the report is theirs, the trace is for fixing).

create table public.consultant_traces (
  report_id uuid primary key references public.consultant_reports on delete cascade,
  updated_at timestamptz not null default now(),
  chars int not null,          -- size of the trace as saved
  trace jsonb not null
);
alter table public.consultant_traces enable row level security;
revoke all on public.consultant_traces from anon, authenticated;
grant select on public.consultant_traces to authenticated;
create policy read_admin on public.consultant_traces for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- Called by the edge function after each turn: the latest trace replaces the one before.
create or replace function public.consultant_trace(p_report uuid, p_trace jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v_chars int := length(p_trace::text);
begin
  if not exists (select 1 from public.consultant_reports where id = p_report) then
    raise exception 'No report with that id';
  end if;
  if v_chars > 8000000 then   -- a runaway trace: keep its outline, drop the look-up results
    p_trace := p_trace - 'turns' || jsonb_build_object('cut', 'over 8 million characters: look-up results dropped',
      'turns', (select coalesce(jsonb_agg(t - 'results'), '[]') from jsonb_array_elements(p_trace->'turns') t));
  end if;
  insert into public.consultant_traces (report_id, updated_at, chars, trace)
  values (p_report, now(), v_chars, p_trace)
  on conflict (report_id) do update set updated_at = now(), chars = excluded.chars, trace = excluded.trace;
end $$;

revoke all on function public.consultant_trace(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.consultant_trace(uuid, jsonb) to service_role;
