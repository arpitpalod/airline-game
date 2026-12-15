-- Migration 0079 (spec 25.7; the consultant firms, step 2 of 5; the owner, 15 Dec 2026: "openrouter has benchmarking I
-- suppose. Use that to group 5-7 nearby models in a group and use them for a particular set", and 13:07 IST: "Step 2 go
-- ahead"; the design is the Project doc airline-game/CONSULTANT-FIRMS.md): BANDS OF MODELS, AND THE BUDGET BAND ON
-- OPENROUTER. No game rule changes: nothing here is read by the engine.
--   * public.ai_bands (G): a band is the models one firm will work with, in the order they are tried, and the depth of
--     its work (turns and quotes a report). top: Claude Opus 5.5. mid: Claude Sonnet 5.5, today's consultant and the
--     default. budget: five to seven open models of about the same strength, reached through OpenRouter.
--   * public.ai_models (G): every model a band may use: provider, the name its API takes, free or its price, the
--     Artificial Analysis score OpenRouter publishes for it, when it last answered or failed.
--   * public.ai_band_build(models, benchmarks) (service role): forms the budget band from OpenRouter's own model list
--     and benchmark list, by rule: models that take tools, with enough room, free or under band_budget_max_usd_mtok;
--     ranked by the Artificial Analysis index named in game.settings band_score_index (intelligence_index: its agentic
--     and coding indexes are retired, always null in OpenRouter's list since 2026); the
--     window of 5 to 7 neighbours whose scores lie within band_spread_max of each other, with at least band_free_min
--     free models and one paid, and the best lowest score. Free models first (best first), then the paid ones, cheapest
--     first, as the last resort. The band stays as built until an admin builds it again (fixed for a season).
--   * public.ai_band_can_build() (players: admins only): the edge function's check before it fetches the lists.
--   * consultant_start(airline, band): a game admin may pick the band, to compare them; everyone else gets the default
--     (game.settings consultant_band, 'mid'). It returns the band's models in order with their prices, and the band's
--     turns and quotes. consultant_reports.band. consultant_finish(..., model): the model that answered.
--   * consultant_lookup: a report's quotes that sell forward count against its band's own number.
--   * admin_ai_bill: the month by provider; each report's look-ups at its own model's prices (a model reached through
--     OpenRouter is paid in full for every turn that re-reads a look-up: no cache); a look-up's tokens are the growth of
--     the whole prompt from one turn to the next, less the writing sent back (the same as 0078's rule where Claude's
--     cache works, and right for a model without one). public.ai_band() for the Admin card.
--   * Edge function consultant version 7 (deploy after the merge): OpenRouter beside Claude, the band's models tried in
--     order (an error, a limit, 60 seconds without an answer or a reply it cannot use moves to the next), and the band
--     built from OpenRouter's lists on an admin's ask. The key is the Supabase secret OPENROUTER_API_KEY.

create table public.ai_bands (
  key text primary key,
  name text not null,
  note text,
  max_turns int not null,
  max_quotes int not null,
  wait_seconds int not null default 60,
  built_at timestamptz,
  built_note text,
  sort int not null default 0
);
alter table public.ai_bands enable row level security;
create policy ai_bands_admin on public.ai_bands for select using (exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin));

create table public.ai_models (
  id text primary key,                        -- '<provider>:<model>', as consultant_reports.model records it
  provider text not null check (provider in ('anthropic', 'openrouter')),
  model text not null,                        -- the name the provider's API takes
  name text not null,
  band text references public.ai_bands on delete set null,
  rank int,                                   -- the order a band tries its models in
  free boolean not null default false,
  usd_mtok_in numeric not null default 0, usd_mtok_out numeric not null default 0,
  usd_mtok_cache_read numeric, usd_mtok_cache_write numeric,
  score numeric, score_of text, scores_as_of timestamptz,
  context int,
  active boolean not null default true,
  last_ok_at timestamptz, last_fail_at timestamptz, last_fail text, fails int not null default 0
);
alter table public.ai_models enable row level security;
create policy ai_models_admin on public.ai_models for select using (exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin));

insert into public.ai_bands (key, name, note, max_turns, max_quotes, sort) values
  ('top', 'Top', 'Claude Opus 5.5: the most capable, the dearest', 12, 5, 1),
  ('mid', 'Mid', 'Claude Sonnet 5.5: the consultant until now', 8, 2, 2),
  ('budget', 'Budget', 'Five to seven open models of about the same strength, through OpenRouter: free ones first, a paid one last', 4, 0, 3);

insert into public.ai_models (id, provider, model, name, band, rank, usd_mtok_in, usd_mtok_out, usd_mtok_cache_read, usd_mtok_cache_write) values
  ('anthropic:claude-opus-5-5', 'anthropic', 'claude-opus-5-5', 'Claude Opus 5.5', 'top', 1, 4, 20, 0.2, 5),
  ('anthropic:claude-sonnet-5-5', 'anthropic', 'claude-sonnet-5-5', 'Claude Sonnet 5.5', 'mid', 1, 2, 10, 0.1, 2.5);

insert into public.game_params (key, num, note) values
  ('band_size_min', 5, 'The budget band: fewest models in it (0079)'),
  ('band_size_max', 7, 'The budget band: most models in it (0079)'),
  ('band_spread_max', 8, 'The budget band: the most its models'' scores (0 to 100) may differ by (0079)'),
  ('band_free_min', 2, 'The budget band: free models it must hold, tried first (0079)'),
  ('band_budget_max_usd_mtok', 1, 'The budget band: dearest a paid model may be, dollars a million tokens, in and out averaged (0079)'),
  ('band_min_context', 64000, 'The budget band: least room a model needs, in tokens (0079)');

insert into game.settings (key, value) values ('consultant_band', 'mid'), ('band_score_index', 'intelligence_index')
  on conflict (key) do update set value = excluded.value;

alter table public.consultant_reports add column band text;
update public.consultant_reports set band = 'mid', model = 'anthropic:' || model where band is null and model not like '%:%';

-- may this caller build a band? (the edge function asks as the signed-in player before it fetches OpenRouter's lists)
create function public.ai_band_can_build() returns boolean
language plpgsql stable security definer set search_path to '' as $$
begin
  perform game.require_admin();
  return true;
end $$;
revoke all on function public.ai_band_can_build() from public, anon;
grant execute on function public.ai_band_can_build() to authenticated, service_role;

-- the budget band from OpenRouter's lists (the edge function passes GET /models' data and GET /benchmarks' data, as sent)
create function public.ai_band_build(p_models jsonb, p_bench jsonb, p_as_of timestamptz default now()) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_min int := game.param('band_size_min'); v_max int := game.param('band_size_max');
        v_spread numeric := game.param('band_spread_max'); v_free int := game.param('band_free_min');
        v_cap numeric := game.param('band_budget_max_usd_mtok'); v_ctx int := game.param('band_min_context');
        v_best record; v_n int; v_band jsonb; v_pool int; v_noscore int;
        v_index text := coalesce((select value from game.settings where key = 'band_score_index'), 'intelligence_index');
begin
  drop table if exists _cand;
  create temp table _cand on commit drop as
  with m as (
    select x ->> 'id' as id, coalesce(x ->> 'name', x ->> 'id') as name,
           coalesce((x #>> '{pricing,prompt}')::numeric, 0) * 1e6 as p_in, coalesce((x #>> '{pricing,completion}')::numeric, 0) * 1e6 as p_out,
           (x ->> 'context_length')::int as ctx,
           coalesce(x -> 'supported_parameters', '[]'::jsonb) ? 'tools' as tools
      from jsonb_array_elements(coalesce(p_models, '[]'::jsonb)) x),
  b as (
    select y ->> 'model_permaslug' as slug, regexp_replace(lower(y ->> 'display_name'), '[^a-z0-9]', '', 'g') as dname,
           (y ->> v_index)::numeric as sc
      from jsonb_array_elements(coalesce(p_bench, '[]'::jsonb)) y
     where (y ->> v_index) is not null)
  select m.id, m.name, m.p_in, m.p_out, m.ctx, (m.p_in = 0 and m.p_out = 0) as free, s.sc
    from m
    -- its score: by OpenRouter's own slug (a dated one too), else by its name without the maker and "(free)"
    left join lateral (
      select b.sc from b
       where b.slug = split_part(m.id, ':', 1) or b.slug like split_part(m.id, ':', 1) || '-%'
          or b.dname = regexp_replace(lower(regexp_replace(regexp_replace(m.name, '^[^:]+:\s*', ''), '\s*\(free\)\s*$', '')), '[^a-z0-9]', '', 'g')
       order by (b.slug = split_part(m.id, ':', 1)) desc, b.sc desc limit 1) s on true
   where m.tools and coalesce(m.ctx, 0) >= v_ctx and m.id not like 'openrouter/%' and m.p_in >= 0 and m.p_out >= 0
     and ((m.p_in = 0 and m.p_out = 0) or (m.p_in + m.p_out) / 2 <= v_cap);
  select count(*) filter (where sc is not null), count(*) filter (where sc is null) into v_pool, v_noscore from _cand;
  delete from _cand where sc is null;
  -- every window of v_min to v_max neighbours by score: the one with the best lowest score that keeps its spread
  -- and holds enough free models and a paid one; the larger, then the cheaper, on a tie
  with r as (select c.*, row_number() over (order by c.sc desc, c.free desc, (c.p_in + c.p_out)) as i from _cand c),
  w as (select a.i as i0, n.n, max(r.sc) - min(r.sc) as spread, min(r.sc) as low,
               count(*) filter (where r.free) as nfree, count(*) filter (where not r.free) as npaid, avg(r.p_in + r.p_out) as price
          from r a cross join generate_series(v_min, v_max) n(n)
          join r on r.i between a.i and a.i + n.n - 1
         group by a.i, n.n having count(*) = n.n)
  select * into v_best from w where w.spread <= v_spread and w.nfree >= v_free and w.npaid >= 1
   order by w.low desc, w.n desc, w.price limit 1;
  if v_best is null then
    return jsonb_build_object('built', false, 'candidates', v_pool, 'no_score', v_noscore,
      'why', format('No %s to %s models with tools lie within %s points of each other with %s free and one paid among %s candidates (%s more have no score); the band stays as it was.',
                    v_min, v_max, v_spread, v_free, v_pool, v_noscore));
  end if;
  update public.ai_models set band = null, rank = null where band = 'budget';
  with r as (select c.*, row_number() over (order by c.sc desc, c.free desc, (c.p_in + c.p_out)) as i from _cand c),
  pick as (select r.*, row_number() over (order by r.free desc, case when r.free then -r.sc else r.p_in + r.p_out end, r.id) as rk
             from r where r.i between v_best.i0 and v_best.i0 + v_best.n - 1)
  insert into public.ai_models (id, provider, model, name, band, rank, free, usd_mtok_in, usd_mtok_out, score, score_of, scores_as_of, context, active)
  select 'openrouter:' || p.id, 'openrouter', p.id, p.name, 'budget', p.rk, p.free, round(p.p_in, 4), round(p.p_out, 4), p.sc, v_index, p_as_of, p.ctx, true
    from pick p
  on conflict (id) do update set band = 'budget', rank = excluded.rank, free = excluded.free, usd_mtok_in = excluded.usd_mtok_in,
    usd_mtok_out = excluded.usd_mtok_out, score = excluded.score, score_of = excluded.score_of,
    scores_as_of = excluded.scores_as_of, context = excluded.context, name = excluded.name, active = true;
  get diagnostics v_n = row_count;
  update public.ai_bands set built_at = now(), built_note = format('%s models, %s %s to %s (within %s), from %s candidates (%s more have no score); OpenRouter''s lists as of %s',
      v_best.n, replace(v_index, '_', ' '), round(v_best.low, 1), round(v_best.low + v_best.spread, 1), v_spread, v_pool, v_noscore, to_char(p_as_of, 'YYYY-MM-DD'))
   where key = 'budget';
  select jsonb_agg(jsonb_build_object('rank', rank, 'model', model, 'free', free, 'score', score) order by rank) into v_band
    from public.ai_models where band = 'budget';
  return jsonb_build_object('built', true, 'candidates', v_pool, 'no_score', v_noscore, 'spread', v_best.spread, 'band', v_band);
end $$;
revoke all on function public.ai_band_build(jsonb, jsonb, timestamptz) from public, anon, authenticated;
grant execute on function public.ai_band_build(jsonb, jsonb, timestamptz) to service_role;

-- a model answered or failed (the edge function, after every call): the Admin card shows it
create function public.ai_model_seen(p_id text, p_ok boolean, p_error text default null) returns void
language sql security definer set search_path to '' as $$
  update public.ai_models set last_ok_at = case when p_ok then now() else last_ok_at end,
         last_fail_at = case when p_ok then last_fail_at else now() end,
         last_fail = case when p_ok then last_fail else left(p_error, 300) end,
         fails = case when p_ok then fails else fails + 1 end
   where id = p_id;
$$;
revoke all on function public.ai_model_seen(text, boolean, text) from public, anon, authenticated;
grant execute on function public.ai_model_seen(text, boolean, text) to service_role;

-- the bands and their models, for the Admin card (game admins)
create function public.ai_band() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  perform game.require_admin();
  return (select coalesce(jsonb_agg(jsonb_build_object('key', b.key, 'name', b.name, 'note', b.note, 'max_turns', b.max_turns,
            'max_quotes', b.max_quotes, 'built_at', b.built_at, 'built_note', b.built_note,
            'default', b.key = coalesce((select value from game.settings where key = 'consultant_band'), 'mid'),
            'models', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'provider', m.provider, 'free', m.free,
                         'usd_mtok_in', m.usd_mtok_in, 'usd_mtok_out', m.usd_mtok_out, 'score', m.score, 'score_of', m.score_of, 'rank', m.rank,
                         'active', m.active, 'last_ok_at', m.last_ok_at, 'last_fail_at', m.last_fail_at, 'last_fail', m.last_fail,
                         'fails', m.fails) order by m.rank), '[]'::jsonb)
                         from public.ai_models m where m.band = b.key)) order by b.sort), '[]'::jsonb)
            from public.ai_bands b);
end $$;
revoke all on function public.ai_band() from public, anon;
grant execute on function public.ai_band() to authenticated;

-- which band writes the game's reports (game admins; a band with no model is refused)
create function public.admin_set_band(p_band text) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform game.require_admin();
  if not exists (select 1 from public.ai_models m where m.band = p_band and m.active) then
    raise exception 'The % band has no models yet', coalesce(p_band, 'null');
  end if;
  insert into game.settings (key, value) values ('consultant_band', p_band) on conflict (key) do update set value = excluded.value;
end $$;
revoke all on function public.admin_set_band(text) from public, anon;
grant execute on function public.admin_set_band(text) to authenticated;

drop function public.consultant_start(uuid);
drop function public.consultant_finish(uuid, boolean, jsonb, int, int, int, numeric, text);

-- public.consultant_start
CREATE OR REPLACE FUNCTION public.consultant_start(p_airline uuid, p_band text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype; s jsonb; v_fee numeric; v_id uuid; pb public.consultant_playbook%rowtype;
        bd public.ai_bands%rowtype; v_models jsonb; v_band text;
begin
  rw := game.actor(p_airline, false);          -- a paused world may ask too; setup and ended are refused by the status
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  perform pg_advisory_xact_lock(hashtext('consultant:' || p_airline::text));
  -- a report still 'working' after 10 minutes never finished (the edge function stops at 150 seconds): fee back
  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')
     from public.consultant_reports x where x.airline_id = p_airline and x.status = 'working' and x.created_at < now() - interval '10 minutes';
  s := public.consultant_status(p_airline);
  if (s ->> 'busy')::boolean then raise exception 'A report for this airline is already being written'; end if;
  if not (s ->> 'can_ask')::boolean then raise exception '%', s ->> 'reason'; end if;
  select * into pb from public.consultant_playbook where active order by version desc limit 1;
  if not found then raise exception 'The consultant has no playbook yet'; end if;
  -- 0079: the band that writes it: a game admin may pick one to compare them; everyone else gets the default
  if p_band is not null and not exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin) then
    raise exception 'Only game admins may pick which models write the report';
  end if;
  v_band := coalesce(p_band, (select value from game.settings where key = 'consultant_band'), 'mid');
  select * into bd from public.ai_bands where key = v_band;
  if not found then raise exception 'No such band of models: %', v_band; end if;
  select jsonb_agg(jsonb_build_object('id', m.id, 'provider', m.provider, 'model', m.model, 'name', m.name, 'free', m.free,
           'usd_mtok', jsonb_build_object('in', m.usd_mtok_in, 'out', m.usd_mtok_out,
                                          'cache_read', coalesce(m.usd_mtok_cache_read, m.usd_mtok_in),
                                          'cache_write', coalesce(m.usd_mtok_cache_write, m.usd_mtok_in))) order by m.rank)
    into v_models from public.ai_models m where m.band = v_band and m.active;
  if v_models is null then raise exception 'The % band has no models yet', v_band; end if;
  v_fee := (s ->> 'fee_inr')::numeric;
  if v_fee > 0 then perform game.book(p_airline, rw.game_day + 1, -v_fee, 'consultant', 'Claude consultant report', -v_fee); end if;
  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook, band)
  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, v_models -> 0 ->> 'id', pb.version, v_band) returning id into v_id;
  return jsonb_build_object('report_id', v_id, 'fee_inr', v_fee, 'model', v_models -> 0 ->> 'model', 'playbook', pb.body,
                            'band', v_band, 'models', v_models, 'wait_seconds', bd.wait_seconds,   -- 0079
                            'actions', public.action_list(true),   -- 0065: what the consultant may recommend (the register)
                            -- 0074: what it may ask (the list), how its report opens and how many quotes may sell forward
                            'lookups', public.lookup_list(false),
                            'opening', (select jsonb_build_object('ask', q.ask, 'read_first', to_jsonb(q.reads)) from public.consultant_prompts q where q.key = 'review' and q.active),
                            'max_quotes', bd.max_quotes,   -- 0079: the band's own depth
                            'max_turns', bd.max_turns,
                            'usd_mtok', v_models -> 0 -> 'usd_mtok');
end $function$;

-- public.consultant_finish
CREATE OR REPLACE FUNCTION public.consultant_finish(p_report uuid, p_ok boolean, p_report_json jsonb, p_tokens_in integer, p_tokens_cached integer, p_tokens_out integer, p_cost_usd numeric, p_error text, p_model text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.consultant_reports%rowtype;
begin
  select * into r from public.consultant_reports where id = p_report for update;
  if not found or r.status <> 'working' then raise exception 'No report is being written with that id'; end if;
  update public.consultant_reports
     set status = case when p_ok then 'done' else 'failed' end, report = p_report_json,
         tokens_in = coalesce(p_tokens_in, 0), tokens_cached = coalesce(p_tokens_cached, 0), tokens_out = coalesce(p_tokens_out, 0),
         cost_usd = coalesce(p_cost_usd, 0), error = left(p_error, 500),
         model = coalesce(p_model, model)   -- 0079: the model that answered last
   where id = p_report;
  if not p_ok and r.fee_inr > 0 then   -- the fee comes back when no report could be written (a free world pays none)
    perform game.book(r.airline_id, (select game_day + 1 from public.worlds where id = r.world_id), r.fee_inr,
                      'consultant', 'Claude consultant fee refunded', r.fee_inr, true);
  end if;
end $function$;

-- public.consultant_lookup
CREATE OR REPLACE FUNCTION public.consultant_lookup(p_report uuid, p_name text, p_args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '45s'
AS $function$
declare r public.consultant_reports%rowtype; l public.consultant_lookups%rowtype; a jsonb := coalesce(p_args, '{}'::jsonb);
begin
  select * into r from public.consultant_reports where id = p_report;
  if not found then raise exception 'No such report'; end if;
  select * into l from public.consultant_lookups where name = p_name and active;
  if not found then return jsonb_build_object('error', 'Unknown look-up'); end if;
  if l.kind <> 'quote' then return game.lookup_core(p_report, r.airline_id, p_name, a); end if;
  begin
    if l.slow then
      update public.consultant_reports set quotes = quotes + 1 where id = p_report and quotes < coalesce((select b.max_quotes from public.ai_bands b where b.key = r.band), game.param('consultant_quotes_max')::int);   -- 0079: the band's own
      if not found then return jsonb_build_object('error', 'No more quotes that sell forward in this report: advise from what you have'); end if;
    end if;
    return game.lookup_core(p_report, r.airline_id, p_name, a);
  exception when others then   -- a fence or a quote's own refusal comes back as words; a quote that failed is not counted
    return jsonb_build_object('error', left(sqlerrm, 200));
  end;
end $function$;

-- public.admin_ai_bill
CREATE OR REPLACE FUNCTION public.admin_ai_bill(p_days integer DEFAULT 7)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_in numeric := game.param('consultant_usd_mtok_in'); v_cw numeric := game.param('consultant_usd_mtok_cache_write');
  v_cr numeric := game.param('consultant_usd_mtok_cache_read'); v_out numeric := game.param('consultant_usd_mtok_out');
  v_fx numeric := game.param('ai_inr_per_usd'); v_ratio numeric; v_measured boolean; v_bill jsonb; v_reports jsonb; v_door jsonb; v_avg jsonb; v_month jsonb;
begin
  perform game.require_admin();
  -- every look-up answer the reports sent, with its share of the next turn's new tokens (null where no turn followed)
  with t as (select r.id, tr.trace from public.consultant_reports r join public.consultant_traces tr on tr.report_id = r.id
              where r.created_at > now() - make_interval(days => greatest(1, p_days))),
  turns as (select t.id, (tt ->> 'turn')::int as n,
                   coalesce((tt #>> '{usage,input_tokens}')::numeric, 0) + coalesce((tt #>> '{usage,cache_creation_input_tokens}')::numeric, 0)
                     + coalesce((tt #>> '{usage,cache_read_input_tokens}')::numeric, 0) as fresh,   -- 0079: the whole prompt
                   coalesce((tt #>> '{usage,output_tokens}')::numeric, 0) as wrote, tt -> 'results' as results,
                   max((tt ->> 'turn')::int) over (partition by t.id) as last_turn
              from t, jsonb_array_elements(t.trace -> 'turns') tt),
  res as (select tu.id, tu.n, tu.last_turn, x ->> 'name' as name, length(coalesce(x ->> 'content', '')) as chars, tu.wrote
            from turns tu, jsonb_array_elements(coalesce(tu.results, '[]'::jsonb)) x)
  select coalesce(jsonb_agg(jsonb_build_object('report', q.id, 'turn', q.n, 'last_turn', q.last_turn, 'name', q.name, 'chars', q.chars,
           'tokens', q.tokens)), '[]'::jsonb)
    into v_bill
    from (select res.id, res.n, res.last_turn, res.name, res.chars,
                 greatest(0, nx.fresh - tu.fresh - res.wrote) * res.chars / nullif(sum(res.chars) over (partition by res.id, res.n), 0) as tokens
            from res join turns tu on tu.id = res.id and tu.n = res.n left join turns nx on nx.id = res.id and nx.n = res.n + 1) q;
  select sum((b ->> 'tokens')::numeric) / nullif(sum((b ->> 'chars')::numeric), 0) into v_ratio
    from jsonb_array_elements(v_bill) b where (b ->> 'tokens')::numeric > 0;
  v_measured := v_ratio is not null;
  v_ratio := coalesce(v_ratio, 1 / game.param('ai_chars_per_token'));
  select coalesce(jsonb_agg(case when (b ->> 'tokens') is null then jsonb_set(b, '{tokens}', to_jsonb((b ->> 'chars')::numeric * v_ratio)) else b end), '[]'::jsonb)
    into v_bill from jsonb_array_elements(v_bill) b;

  select coalesce(jsonb_agg(z.j order by z.at desc), '[]'::jsonb) into v_reports from (
    select r.created_at as at, jsonb_build_object(
      'at', r.created_at, 'airline', al.code, 'model', r.model, 'band', r.band, 'provider', px.provider, 'status', r.status, 'turns', jsonb_array_length(coalesce(tr.trace -> 'turns', '[]'::jsonb)),
      'tokens', jsonb_build_object('fresh', r.tokens_in, 'cached', r.tokens_cached, 'written', r.tokens_out),
      'usd', r.cost_usd, 'inr', round(r.cost_usd * v_fx, 2),
      'lines', coalesce((
        select jsonb_agg(l.j order by l.k, l.turn)
          from (select 0 as k, 1 as turn, jsonb_build_object('what', 'playbook and tools', 'turn', 1,
                         'tokens', round(coalesce((tr.trace #>> '{turns,0,usage,cache_creation_input_tokens}')::numeric, 0)
                                         + case when px.provider = 'openrouter' then coalesce((tr.trace #>> '{turns,0,usage,input_tokens}')::numeric, 0)
                                                + coalesce((tr.trace #>> '{turns,0,usage,cache_read_input_tokens}')::numeric, 0) else 0 end),
                         'turns', jsonb_array_length(coalesce(tr.trace -> 'turns', '[]'::jsonb)),   -- 0079: paid on every turn
                         'usd', round((coalesce((tr.trace #>> '{turns,0,usage,cache_creation_input_tokens}')::numeric, 0) * px.p_cw
                                       + coalesce((tr.trace #>> '{turns,0,usage,cache_read_input_tokens}')::numeric, 0) * px.p_cr
                                       + case when px.provider = 'openrouter' then coalesce((tr.trace #>> '{turns,0,usage,input_tokens}')::numeric, 0) * px.p_in else 0 end
                                       + (coalesce((tr.trace #>> '{turns,0,usage,cache_creation_input_tokens}')::numeric, 0) + coalesce((tr.trace #>> '{turns,0,usage,cache_read_input_tokens}')::numeric, 0)
                                          + case when px.provider = 'openrouter' then coalesce((tr.trace #>> '{turns,0,usage,input_tokens}')::numeric, 0) else 0 end)
                                         * case when px.provider = 'openrouter' then px.p_in else px.p_cr end
                                         * greatest(0, jsonb_array_length(coalesce(tr.trace -> 'turns', '[]'::jsonb)) - 1)) / 1e6, 4)) as j
                 union all
                select 1, (b ->> 'turn')::int, jsonb_build_object('what', b ->> 'name', 'turn', (b ->> 'turn')::int, 'chars', (b ->> 'chars')::int,
                         'tokens', round((b ->> 'tokens')::numeric),
                         'usd', round((b ->> 'tokens')::numeric * case when px.provider = 'openrouter'
                                          then px.p_in * (1 + greatest(0, (b ->> 'last_turn')::int - (b ->> 'turn')::int - 1))
                                          else px.p_cw + px.p_cr * greatest(0, (b ->> 'last_turn')::int - (b ->> 'turn')::int - 1) end / 1e6, 4))
                  from jsonb_array_elements(v_bill) b where (b ->> 'report')::uuid = r.id
                 union all
                select 2, (tt ->> 'turn')::int, jsonb_build_object('what', 'the consultant''s writing', 'turn', (tt ->> 'turn')::int,
                         'tokens', (tt #>> '{usage,output_tokens}')::numeric,
                         'usd', round((tt #>> '{usage,output_tokens}')::numeric * px.p_out / 1e6, 4))
                  from jsonb_array_elements(coalesce(tr.trace -> 'turns', '[]'::jsonb)) tt where tt -> 'usage' is not null) l), '[]'::jsonb)) as j
      from public.consultant_reports r join public.airlines al on al.id = r.airline_id
      left join public.consultant_traces tr on tr.report_id = r.id
      left join lateral (select coalesce(m.provider, 'anthropic') as provider, coalesce(m.usd_mtok_in, v_in) as p_in,
                                coalesce(m.usd_mtok_cache_write, m.usd_mtok_in, v_cw) as p_cw, coalesce(m.usd_mtok_cache_read, m.usd_mtok_in, v_cr) as p_cr,
                                coalesce(m.usd_mtok_out, v_out) as p_out
                           from (select 1) one left join public.ai_models m on m.id = r.model) px on true
     where r.created_at > now() - make_interval(days => greatest(1, p_days))) z;

  select coalesce(jsonb_agg(z.j order by z.day desc, z.code), '[]'::jsonb) into v_door from (
    select (dl.at at time zone 'utc')::date as day, al.code, jsonb_build_object('day', (dl.at at time zone 'utc')::date, 'airline', al.code,
             'calls', count(*), 'refused', count(*) filter (where dl.refused is not null), 'chars', sum(dl.chars),
             'tokens_about', round(sum(dl.chars) * v_ratio),
             'usd_if_read_once', round(sum(dl.chars) * v_ratio * v_in / 1e6, 4), 'inr_if_read_once', round(sum(dl.chars) * v_ratio * v_in / 1e6 * v_fx, 2)) as j
      from public.door_log dl join public.airlines al on al.id = dl.airline_id
     where dl.at > now() - make_interval(days => greatest(1, p_days))
     group by 1, 2) z;

  -- each look-up on average, the reports and the door together: what one read of it costs
  -- (a report's read counts its measured tokens; a door's read, its characters at the measured ratio)
  select coalesce(jsonb_agg(jsonb_build_object('name', z.name, 'reads', z.n, 'chars', round(z.c), 'tokens', round(z.t),
                                               'usd_a_read', round(z.t * v_in / 1e6, 4), 'inr_a_read', round(z.t * v_in / 1e6 * v_fx, 2))
                            order by z.t desc), '[]'::jsonb)
    into v_avg
    from (select u.name, count(*) as n, avg(u.chars) as c, avg(u.tokens) as t from (
            select b ->> 'name', (b ->> 'chars')::int, (b ->> 'tokens')::numeric from jsonb_array_elements(v_bill) b
            union all
            select dl.name, dl.chars, dl.chars * v_ratio from public.door_log dl where dl.refused is null and dl.chars is not null
                                                                and dl.at > now() - make_interval(days => greatest(1, p_days))) u(name, chars, tokens)
          group by u.name) z;

  select jsonb_build_object('spent_usd', coalesce(sum(r.cost_usd), 0), 'spent_inr', round(coalesce(sum(r.cost_usd), 0) * v_fx, 2),
                            'budget_usd', game.param('consultant_budget_usd_month'),
                            'spent_pct', round(100 * coalesce(sum(r.cost_usd), 0) / nullif(game.param('consultant_budget_usd_month'), 0), 1),
                            'reports', count(*),
                            'by_provider', (select coalesce(jsonb_object_agg(p, u), '{}'::jsonb) from (
                               select coalesce(m.provider, 'anthropic') p, round(sum(r2.cost_usd), 4) u
                                 from public.consultant_reports r2 left join public.ai_models m on m.id = r2.model
                                where r2.created_at >= date_trunc('month', now()) group by 1) z))   -- 0079
    into v_month
    from public.consultant_reports r where r.created_at >= date_trunc('month', now());

  return jsonb_build_object('days', greatest(1, p_days), 'month', v_month, 'tokens_a_char', round(v_ratio, 4),
                            'ratio_measured', v_measured,
                            'by_lookup', v_avg, 'reports', v_reports, 'door', v_door);
end $function$;

revoke all on function public.consultant_start(uuid, text) from public, anon;
grant execute on function public.consultant_start(uuid, text) to authenticated, service_role;
revoke all on function public.consultant_finish(uuid, boolean, jsonb, int, int, int, numeric, text, text) from public, anon, authenticated;
grant execute on function public.consultant_finish(uuid, boolean, jsonb, int, int, int, numeric, text, text) to service_role;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
