# Migration 0067: the old selling screens go, and their functions with them (the closing list's fourth merge, first half;
# spec 14.55). One rule changes: a player's new route sells the airline's way from its first day. With that one line put
# back as it was, the 200-day season prints the fingerprint from before; with it, a new one (tools/pgtest/FINGERPRINT).
HEAD = r"""-- 0067: the old selling screens go, and their functions with them (spec 14.55; the closing list of section 23,
-- merge 4, first half). The list is section 21's (agreed 3 Dec 2026): the week sheet and its levers, Compare the ways,
-- a route's own overbooking, Saver closing and way of selling, the Seats on sale graph, What works where, the practice
-- flight, How it compares. What a player chooses about selling is now: fares on the price list or autopilot's, the way of
-- selling, overbooking and Saver closing for the whole airline (set_pricing, set_rm_network), where an international
-- route sells (set_sell_where), connections over a route (set_network) and a forecast for chosen flight weeks
-- (set_forecast). One rule changes with it, the third point below; nothing else in any result does (the 200-day
-- season with that point put back prints the fingerprint from before).
--
--  * Gone: public.set_strategy (a way of selling for one route), public.set_rm_route (overbooking and Saver closing for
--    one route), public.set_rm_weeks (the week sheet's levers: a way of selling, overbooking, Saver closing, a fare floor
--    and ceiling for chosen flight weeks), public.rm_week (the week sheet) and public.rm_alerts (flight weeks to look at).
--  * public.set_forecast stands by itself (it used set_rm_weeks for its checks and its write): the same checks, the same
--    row. A week out of range now says "The forecast can be set for flight weeks a to b".
--  * THE ONE RULE THAT CHANGES: a player's new route sells the airline's way from its first day (game.route_plan_new
--    took Balanced whatever the airline had chosen, and the app then set the way picked when opening it; with no
--    setting on a route any more, nothing could have put a new route right but saving the airline's way again).
--  * Players' routes in worlds still open: any overbooking or Saver closing of the route's own is cleared, and where an
--    airline's routes sold in different ways they all take the way most of them had, which becomes the airline's.
--    Flight weeks keep only a forecast set by hand. (Live, 11 Dec: no player has a route in an open world.)
--  * route_plans.strategy, overbook and saver_days and route_week_plans' older columns stay, because the engine reads
--    them: the computer-run airlines still choose a way of selling route by route and answer a new rival there
--    (game.bot_selling, unchanged). Nothing a player can call writes them any more.
--  * What works where (public.sector_insights) is for admins only: the computer-run airlines still read it; no player
--    screen does, so the consultant no longer does either (look-up what_works_where gone; playbook version 6).
--  * The register (0065): the rows of the three dropped actions go; game.register_gaps() stays empty.

drop function public.set_strategy(uuid, uuid, text);
drop function public.set_rm_route(uuid, uuid, text, integer);
drop function public.rm_week(uuid, uuid, integer);
drop function public.rm_alerts(uuid, uuid);

-- ---------- the forecast for chosen flight weeks, by itself ----------
create or replace function public.set_forecast(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer) returns integer
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype; v_first int; v_last int; v_n int;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  if p_pct is null or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;
  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then
    raise exception 'Fares are on the price list: let autopilot move them first'; end if;
  if not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_first := (rw.game_day + 6) / 7 + 1;   -- the next week of selling: a forecast counts from there
  v_last := v_first + game.param('sale_weeks')::int - 1;
  if exists (select 1 from unnest(p_weeks) x where x is null or x < v_first or x > v_last) then
    raise exception 'The forecast can be set for flight weeks % to %', v_first, v_last; end if;
  insert into public.route_week_plans (route_id, week, demand_pct, set_day)
  select p_route, q.w, nullif(p_pct, 0), rw.game_day from (select distinct x as w from unnest(p_weeks) x) q
  on conflict (route_id, week) do update set demand_pct = excluded.demand_pct, set_day = excluded.set_day;
  get diagnostics v_n = row_count;
  -- 0 hands the weeks back to autopilot: a week with nothing set has no row
  delete from public.route_week_plans wp
   where wp.route_id = p_route and wp.week = any (p_weeks)
     and wp.policy is null and wp.overbook is null and wp.saver_days is null and wp.fare_min is null and wp.fare_max is null and wp.demand_pct is null;
  return v_n;
end $$;
revoke all on function public.set_forecast(uuid, uuid, integer[], integer) from public, anon;
grant execute on function public.set_forecast(uuid, uuid, integer[], integer) to authenticated, service_role;

drop function public.set_rm_weeks(uuid, uuid, integer, integer, jsonb);

-- ---------- players' routes in worlds still open: one way for the airline, nothing of the route's or the week's own ----------
-- an airline from before 0058 has no row of airline-wide choices: it gets one holding what the engine used for it
insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
select al.id, 'balanced', 'standard', 7, 'autopilot'
  from public.airlines al join public.worlds w on w.id = al.world_id and w.status <> 'ended'
 where not al.is_ai and not exists (select 1 from public.airline_rm n where n.airline_id = al.id);
-- the airline's way: the way most of its open routes sell today
with way as (
  select al.id as airline_id, mode() within group (order by pl.strategy) as policy
    from public.airlines al
    join public.worlds w on w.id = al.world_id and w.status <> 'ended'
    join public.routes r on r.airline_id = al.id and r.status = 'open'
    join public.route_plans pl on pl.route_id = r.id
   where not al.is_ai
   group by al.id)
update public.airline_rm n set policy = way.policy from way where way.airline_id = n.airline_id and n.policy is distinct from way.policy;

update public.route_plans pl
   set strategy = n.policy, overbook = null, saver_days = null
  from public.routes r
  join public.airlines al on al.id = r.airline_id and not al.is_ai
  join public.worlds w on w.id = al.world_id and w.status <> 'ended'
  join public.airline_rm n on n.airline_id = al.id
 where r.id = pl.route_id and r.status = 'open'
   and (pl.overbook is not null or pl.saver_days is not null or pl.strategy is distinct from n.policy);

update public.route_week_plans wp
   set policy = null, overbook = null, saver_days = null, fare_min = null, fare_max = null
  from public.routes r
  join public.airlines al on al.id = r.airline_id
  join public.worlds w on w.id = al.world_id and w.status <> 'ended'
 where r.id = wp.route_id
   and (wp.policy is not null or wp.overbook is not null or wp.saver_days is not null or wp.fare_min is not null or wp.fare_max is not null);
delete from public.route_week_plans wp using public.routes r, public.airlines al, public.worlds w
 where r.id = wp.route_id and al.id = r.airline_id and w.id = al.world_id and w.status <> 'ended' and wp.demand_pct is null;

-- ---------- What works where: the computer-run airlines' own; no player reads it ----------
drop policy if exists read_all on public.sector_insights;
create policy read_admin on public.sector_insights for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- the register ----------
delete from public.player_actions where fn in ('set_strategy', 'set_rm_route', 'set_rm_weeks');
update public.player_actions
   set does = replace(does, 'policy is the way of selling for every route at once (it replaces each route''s own): Balanced is autopilot''s own way.',
                      'policy is the way of selling for every route of the airline (a route has none of its own): Balanced is autopilot''s own way; the look-up chair shows under ways what another way has cost a route on its last four flown weeks.')
 where fn = 'set_rm_network';
update public.player_actions set does = 'Sells the coming flight weeks forward under another way of selling, overbooking or Saver closing for the whole airline. Changes nothing.'
 where fn = 'rm_preview';
do $$ begin
  if not exists (select 1 from public.player_actions where fn = 'set_rm_network' and does like '%a route has none of its own%') then
    raise exception 'the register row of set_rm_network was not rewritten'; end if;
  if exists (select 1 from game.register_gaps()) then
    raise exception 'the register is missing: %', (select string_agg(g::text, ', ') from game.register_gaps() g); end if;
end $$;

-- ---------- the consultant's playbook, version 6 ----------
do $$ begin
  if (select position('A way of selling that costs money: back to Balanced (set_strategy).' in p.body)
        from public.consultant_playbook p where p.active order by p.version desc limit 1) = 0 then
    raise exception 'the playbook no longer holds the sentence to rewrite'; end if;
end $$;
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model,
       replace(p.body, 'A way of selling that costs money: back to Balanced (set_strategy).',
               'A way of selling that costs money: back to Balanced, for the whole airline (set_rm_network); a route has no way of selling, overbooking or Saver closing of its own.')
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""

PATCHES = [
    # a player's new route sells the airline's way
    ('game.route_plan_new', [
        ("""  select new.id, new.airline_id, coalesce((select game.bot_pick(al.code) from public.airlines al where al.id = new.airline_id and al.is_ai), 'balanced')
""",
         """  select new.id, new.airline_id, coalesce((select game.bot_pick(al.code) from public.airlines al where al.id = new.airline_id and al.is_ai),
                                          -- 0067: a player's route sells the airline's way (it has none of its own)
                                          (select n.policy from public.airline_rm n where n.airline_id = new.airline_id), 'balanced')
"""),
    ]),
    # the consultant no longer reads What works where
    ('public.consultant_data', [
        ("""  elsif p_tool = 'what_works_where' then
    select jsonb_agg(jsonb_build_object('sector', band, 'airlines_on_market', shape, 'way_of_selling', strategy, 'routes', routes,
                                        'load', round(load, 3), 'fare_vs_reference', round(fare_index, 3), 'revenue_per_seat_vs_reference', round(rev_index, 3)))
      into v_out from public.sector_insights
     where world_id = w.id and week = (select max(week) from public.sector_insights where world_id = w.id);

""",
         ""),
    ]),
]

TAIL = ""
