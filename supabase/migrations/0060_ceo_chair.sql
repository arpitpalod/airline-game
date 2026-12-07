-- 0060: the CEO's chair, its first three parts (spec 14.48; section 21, stage 3, first merge).
--
-- A market as its airline's chief sees it, from what is already kept: capacity (the standing schedule and the last four
-- flown flight weeks), the score (what those weeks earned of what they could, 0056) and why (the gap by cause, 0057).
-- Read only. No table, no existing function and no rule is touched: nothing an airline earns changes.
--
-- Also closes a hole in 0059's public.markets_seen: its owner check compared the caller with the airline's owner, and a
-- computer-run airline has none, so the comparison was null and any signed-in player could ask for a computer-run
-- airline's view of the markets. With autopilot's knowledge switched off that view is the truth every player's own
-- call returns too, so nothing was exposed; switched on it would have been the computer-run airlines' estimates.
--
-- And takes out a line 0055 left twice in game.tick: the hourly call that moves old week-by-week detail to files was made
-- twice in the same minute. Seen live on 7 Dec 2026 (the first real files): one call moved the five flight weeks, the
-- other lost the race and answered 500 with nothing removed. Harmless, but an error in the log every time.
--
-- Until now the score was for admins only (0056: "players see their scores when the two chairs are built"). The table stays
-- admins-only; an airline reads its own markets through this function, which leaves out the workings a player is not
-- meant to see (the seat's worth on the best path, the travellers at each fare).

create or replace function public.chair(p_airline uuid, p_route uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; r public.routes%rowtype; v_a text; v_b text; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  select * into r from public.routes where id = p_route and airline_id = p_airline;
  if not found then raise exception 'Not your route'; end if;
  v_a := least(r.origin, r.dest); v_b := greatest(r.origin, r.dest);

  with
  -- the standing schedule on the city pair, every airline (public already: rotations and seat counts)
  sched as (
    select x.airline_id, sum(ro.weekly_trips)::float8 as trips,
           sum(ro.weekly_trips * (ac.seats_econ + ac.seats_biz) * 2)::float8 as seats
      from public.routes x
      join public.rotations ro on ro.route_id = x.id
      join public.aircraft ac on ac.id = ro.aircraft_id
     where x.world_id = r.world_id and x.status = 'open' and least(x.origin, x.dest) = v_a and greatest(x.origin, x.dest) = v_b
     group by x.airline_id),
  tot as (select coalesce(sum(seats), 0) as seats from sched),
  -- the airline's last four flight weeks with a score, on all its routes
  sc as (
    select s.route_id, s.week, s.ask::float8 as ask, s.earned::float8 as earned, s.could::float8 as could,
           s.could_free::float8 as could_free, s.spill::float8 as spill, s.spoil::float8 as spoil,
           coalesce(s.c_fc, 0)::float8 as c_fc, coalesce(s.c_ps, 0)::float8 as c_ps,
           coalesce(s.c_rv, 0)::float8 as c_rv, coalesce(s.c_ot, 0)::float8 as c_ot,
           dense_rank() over (order by s.week desc) as k
      from public.route_week_scores s
      join public.routes x on x.id = s.route_id
     where x.airline_id = p_airline),
  last4 as (select * from sc where k <= 4),
  mine as (select * from last4 where route_id = p_route),
  -- the same flight weeks as they flew
  fl as (
    select coalesce(sum(w.seats_e + w.seats_b), 0)::float8 as seats,
           coalesce(sum(coalesce(w.flown_e, 0) + coalesce(w.flown_b, 0)), 0)::float8 as flew,
           coalesce(sum(w.spill), 0)::float8 as turned,
           coalesce(sum(w.bk_cx + w.bk_cxb), 0)::float8 as cx
      from mine m join public.route_weeks w on w.route_id = m.route_id and w.week = m.week)
  select jsonb_build_object(
      'weeks', (select count(*) from mine),
      'week_from', (select min(week) from mine), 'week_to', (select max(week) from mine),
      'capacity', jsonb_build_object(
          'seats_week', coalesce((select seats from sched where airline_id = p_airline), 0),
          'trips_week', coalesce((select trips from sched where airline_id = p_airline), 0),
          'seats_all', (select seats from tot),
          'rivals', coalesce((select jsonb_agg(jsonb_build_object('name', al.name, 'seats', s.seats) order by s.seats desc, al.name)
                                from sched s join public.airlines al on al.id = s.airline_id where s.airline_id <> p_airline), '[]'::jsonb),
          'seats', (select seats from fl), 'flew', (select flew from fl), 'turned_away', (select turned from fl),
          'connecting', (select cx from fl),
          'more_seats', (select round(coalesce(sum(greatest(0, could_free - could)), 0)::numeric) from mine)),
      'score', jsonb_build_object(
          'ask', (select coalesce(sum(ask), 0) from mine),
          'earned', (select round(coalesce(sum(earned), 0)::numeric) from mine),
          'could', (select round(coalesce(sum(could), 0)::numeric) from mine),
          'spill', (select round(coalesce(sum(spill), 0)::numeric) from mine),
          'spoil', (select round(coalesce(sum(spoil), 0)::numeric) from mine),
          'others_earned', (select round(coalesce(sum(earned), 0)::numeric) from last4 where route_id <> p_route),
          'others_could', (select round(coalesce(sum(could), 0)::numeric) from last4 where route_id <> p_route),
          'network_earned', (select round(coalesce(sum(earned), 0)::numeric) from last4),
          'network_ask', (select coalesce(sum(ask), 0) from last4)),
      'why', jsonb_build_object(
          'forecast', (select round(coalesce(sum(c_fc), 0)::numeric) from mine),
          'price', (select round(coalesce(sum(c_ps), 0)::numeric) from mine),
          'rivals', (select round(coalesce(sum(c_rv), 0)::numeric) from mine),
          'ways', (select round(coalesce(sum(c_ot), 0)::numeric) from mine)))
    into v_out;
  return v_out;
end $$;
revoke all on function public.chair(uuid, uuid) from public, anon;
grant execute on function public.chair(uuid, uuid) to authenticated, service_role;
comment on function public.chair(uuid, uuid) is
  'The CEO''s chair for one of an airline''s markets: capacity, the score of its last four flown flight weeks and the gap by cause. Read only; own airline, the server or an admin.';

-- public.markets_seen
CREATE OR REPLACE FUNCTION public.markets_seen(p_airline uuid, p_airports text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.airlines%rowtype; j jsonb; v_z float8; v_zc float8; v_so float8; v_s0 float8; v_reg text; v_out jsonb;
  v_sb float8; v_sl float8; v_su float8;
begin
  select * into a from public.airlines where id = p_airline;
  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  j := game.params_for(a.world_id);
  v_z := game.ap_z(case when a.is_ai then coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8) else (j ->> 'autopilot_skill')::float8 end,
                   (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8);
  v_zc := least(1, v_z); v_so := (j ->> 'ap_obs_sd')::float8; v_s0 := coalesce((j ->> 'ap_prior_sd')::float8, 0);
  v_reg := game.world_region(a.world_id);
  -- the region's usual mix of travellers: what autopilot assumes until a full study or its own flights say otherwise
  select sum(m.n_biz) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0), sum(m.n_lei) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0),
         sum(m.n_bud) / nullif(sum(m.n_biz + m.n_lei + m.n_bud), 0)
    into v_sb, v_sl, v_su from public.markets m where m.zone = v_reg;
  select coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object(
           'n_biz', case when v_zc = 0 then m.n_biz when e.mix then m.n_biz * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_biz / t.tot + v_zc * v_sb) end,
           'n_lei', case when v_zc = 0 then m.n_lei when e.mix then m.n_lei * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_lei / t.tot + v_zc * v_sl) end,
           'n_bud', case when v_zc = 0 then m.n_bud when e.mix then m.n_bud * e.mult else t.tot * e.mult * ((1 - v_zc) * m.n_bud / t.tot + v_zc * v_su) end,
           'est_lo', t.tot * e.mult * exp(-2 * v_zc * e.sd), 'est_hi', t.tot * e.mult * exp(2 * v_zc * e.sd), 'est_src', e.src)), '[]'::jsonb)
    into v_out
    from public.markets m
    cross join lateral (select greatest(1e-9, (m.n_biz + m.n_lei + m.n_bud)::float8) as tot) t
    left join lateral (select rk.* from public.routes r join game.route_knowledge rk on rk.route_id = r.id
                        where r.airline_id = p_airline and r.status = 'open' and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b
                        limit 1) rk on true
    left join game.market_knowledge mk on mk.airline_id = p_airline and mk.a = m.a and mk.b = m.b
    cross join lateral (select
        case when v_zc = 0 then 1
             when rk.route_id is not null then exp(greatest(-3, least(3, game.ap_lvl(v_zc, v_so, rk.flown, rk.prior_err, rk.prior_sd, rk.obs_sum))))
             when mk.airline_id is not null then exp(greatest(-3, least(3, v_zc * mk.err)))
             else exp(greatest(-3, least(3, v_zc * v_s0 * game.hash_normal('lv:' || p_airline::text || m.a || m.b)))) end::float8 as mult,
        case when rk.route_id is not null then case when rk.flown > 0 and coalesce(v_so, 0) > 0 and rk.prior_sd > 0
                                                      then 1 / sqrt(1 / rk.prior_sd ^ 2 + rk.flown / v_so ^ 2) else rk.prior_sd end
             when mk.airline_id is not null then mk.sd else v_s0 end::float8 as sd,
        case when v_zc = 0 then 'known' when rk.route_id is not null and rk.flown > 0 then 'flown' when rk.route_id is not null then rk.prior_src
             when mk.airline_id is not null then mk.src else 'none' end as src,
        coalesce(rk.prior_src, mk.src) = 'full' or coalesce(rk.flown, 0) >= 13 as mix) e
   where m.a = any(p_airports) or m.b = any(p_airports);
  return v_out;
end $function$;

-- game.tick
CREATE OR REPLACE FUNCTION game.tick()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rec record;
  w public.worlds%rowtype;
  v_due int; v_done int := 0; v_n int; v_early boolean;
  v_t1 timestamptz; v_ms int[]; v_from int; v_err text; v_state text; v_ctx text;   -- for engine_runs (0051)
  v_max int := 7 * greatest(1, game.param('tick_max_days')::int / 7);   -- whole weeks
begin
  for rec in
    select x.id, x.name, x.min_players, x.join_deadline,
           (select count(*) from public.airlines a where a.world_id = x.id and not a.is_ai) as players
      from public.worlds x where x.status = 'setup' and x.min_players is not null
  loop
    if rec.players >= rec.min_players then
      begin
        perform game.start_world(rec.id);
        insert into public.news (world_id, game_day, kind, body)
        values (rec.id, 0, 'world', format('%s starts with %s airlines: 13 weeks of pre-launch, then first flights.', rec.name, rec.players));
        if coalesce(game.param('start_first_week'), 0) >= 1 then
          select * into w from public.worlds where id = rec.id;
          update public.worlds set started_at = now() - make_interval(secs => game.clock_seconds(w, 7)) where id = rec.id;
          for i in 1..7 loop perform game.run_day(rec.id); end loop;
        end if;
      exception when others then
        get stacked diagnostics v_err = message_text, v_state = returned_sqlstate, v_ctx = pg_exception_context;
        insert into game.engine_log (world_id, game_day, message) values (rec.id, 0, 'start: ' || sqlerrm);
        insert into public.engine_runs (world_id, from_day, to_day, days, error, sqlstate, context)
        values (rec.id, 0, 0, 0, 'start: ' || v_err, v_state, left(v_ctx, 4000));
      end;
    elsif rec.join_deadline is not null and rec.join_deadline < now() then
      update public.worlds set status = 'ended', closed_at = now() where id = rec.id;
      insert into public.news (world_id, game_day, kind, body)
      values (rec.id, 0, 'world', format('%s closed: %s of the %s players needed joined in time.', rec.name, rec.players, rec.min_players));
    end if;
  end loop;

  for rec in select id from public.worlds where status = 'running' loop
    v_due := game.due_day(rec.id);
    select * into w from public.worlds where id = rec.id;
    v_early := w.turn_mode = 'ready' and w.game_day >= w.prelaunch_weeks * 7 and w.game_day + 7 <= w.season_days
               and v_due < w.game_day + 7
               and exists (select 1 from public.airlines a where a.world_id = w.id and not a.is_ai and a.status = 'active')
               and not exists (select 1 from public.airlines a where a.world_id = w.id and not a.is_ai and a.status = 'active'
                                                              and coalesce(a.ready_day, -1) < w.game_day);
    if v_early then v_due := w.game_day + 7; end if;
    v_n := 0; v_ms := '{}'; v_err := null; v_state := null; v_ctx := null; v_from := w.game_day;
    while v_n < v_max and (select game_day from public.worlds where id = rec.id) < v_due loop
      v_t1 := clock_timestamp();
      begin
        perform game.run_day(rec.id);
      exception when others then
        get stacked diagnostics v_err = message_text, v_state = returned_sqlstate, v_ctx = pg_exception_context;
        insert into game.engine_log (world_id, game_day, message)
        select rec.id, game_day + 1, sqlerrm from public.worlds where id = rec.id;
        exit;
      end;
      v_ms := v_ms || round(extract(epoch from clock_timestamp() - v_t1) * 1000)::int;
      v_n := v_n + 1;
      v_done := v_done + 1;
    end loop;
    if v_n > 0 or v_err is not null then   -- one row per world per run: the days played, each day's time, any error
      insert into public.engine_runs (world_id, from_day, to_day, days, ms, day_ms, error, sqlstate, context)
      values (rec.id, v_from, v_from + v_n, v_n, (select sum(x) from unnest(v_ms) x), v_ms, v_err, v_state, left(v_ctx, 4000));
    end if;
    if v_early then   -- played early: the clock counts the next week from now
      select * into w from public.worlds where id = rec.id;
      update public.worlds set started_at = now() - make_interval(secs => game.clock_seconds(w, w.game_day)), paused_seconds = 0
       where id = rec.id;
    end if;
  end loop;
  if extract(minute from now())::int = 7 then perform game.prune_logs(); end if;   -- once an hour
  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
  return v_done;
end $function$;
