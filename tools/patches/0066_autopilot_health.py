# Migration 0066: autopilot on a route, with its health (the closing list's third merge, spec 14.54).
HEAD = r"""-- 0066: autopilot on a route, with its health (spec 14.54; the closing list of section 23, third merge).
-- The owner's asks of 9 Dec in place of the price test's button: tell the player what autopilot is doing and learning on
-- a route, and show its health there in red, orange and green. The rule he agreed on 11 Dec:
--   health = the money a route lost through not knowing the market (the forecast gone wrong, the price read wrong,
--   rivals' fares seen late: the score's causes c_fc, c_ps, c_rv) out of what its flight weeks could have earned with the
--   market fully known (could), over the airline's last four flown flight weeks. Rupees lost in every 100.
--   Green under health_green (3), orange up to health_red (10), red above: "yes okay", 11 Dec.
-- Read only: public.autopilot(airline, route) gives it for one route or for every open route, least known first, with
-- what autopilot is doing there (flight weeks flown and what its forecast started from; trying out fares: not yet,
-- from next week, week n of 4, done) and the last 26 flown weeks of the same figure. Nothing in the engine changes.
-- No button comes with it (principle 11: nothing to press). The paid way to know a market sooner is the route study
-- that already sits on the route page: what a study changes now shows here.
-- The consultant (principle 14): the selling look-up carries each route's health, and the playbook says what it means.

insert into public.game_params (key, num, note) values
('health_green', 3, 'autopilot''s health on a route: green while it loses less than this many rupees in 100 through not knowing the market (0066)'),
('health_red', 10, 'and red above this many; orange between (0066)');

create or replace function public.autopilot(p_airline uuid, p_route uuid default null) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; j jsonb; v_learns boolean; v_list boolean; v_nxt int; v_g numeric; v_r numeric; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  if p_route is not null and not exists (select 1 from public.routes x where x.id = p_route and x.airline_id = p_airline) then
    raise exception 'Not your route'; end if;
  j := game.params_for(a.world_id);
  v_learns := game.ap_z(case when a.is_ai then coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8) else (j ->> 'autopilot_skill')::float8 end,
                        (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8) > 0;
  v_list := not a.is_ai and coalesce((select n.pricing = 'list' from public.airline_rm n where n.airline_id = p_airline), false);
  v_g := game.param('health_green'); v_r := game.param('health_red');
  select (w.game_day + 6) / 7 + 1 into v_nxt from public.worlds w where w.id = a.world_id;

  with
  -- every flown flight week of the airline with a score; k counts its weeks back from the latest (as the chair, 0060)
  sc as (
    select s.route_id, s.week, s.could::float8 as could,
           (coalesce(s.c_fc, 0) + coalesce(s.c_ps, 0) + coalesce(s.c_rv, 0))::float8 as lost,
           coalesce(s.c_fc, 0)::float8 as fc, coalesce(s.c_ps, 0)::float8 as ps, coalesce(s.c_rv, 0)::float8 as rv,
           dense_rank() over (order by s.week desc) as k
      from public.route_week_scores s join public.routes x on x.id = s.route_id
     where x.airline_id = p_airline),
  h as (
    select route_id, count(*)::int as weeks, sum(could) as could, sum(lost) as lost, sum(fc) as fc, sum(ps) as ps, sum(rv) as rv
      from sc where k <= 4 group by route_id),
  -- the same figure week by week: each flown week with the three before it on that route, the last 26
  tr as (
    select route_id, week, k,
           sum(lost) over w4 / nullif(sum(could) over w4, 0) as share
      from sc window w4 as (partition by route_id order by week rows between 3 preceding and current row)),
  rt as (
    select x.id, x.origin, x.dest from public.routes x
     where x.airline_id = p_airline and x.status = 'open' and (p_route is null or x.id = p_route)),
  o as (
    select rt.id, rt.origin, rt.dest, coalesce(kn.flown, 0) as flown, coalesce(kn.prior_src, 'none') as started,
           coalesce(h.weeks, 0) as weeks,
           case when h.could > 0 then round((100 * h.lost / h.could)::numeric, 1) end as per100,
           case when h.weeks > 0 then round((h.lost / h.weeks)::numeric) end as lost_week,
           case when h.weeks > 0 then jsonb_build_object('forecast', round((h.fc / h.weeks)::numeric), 'price', round((h.ps / h.weeks)::numeric),
                                                         'rivals', round((h.rv / h.weeks)::numeric)) end as by_cause,
           case pt.state when 'early' then 'early' when 'open' then 'soon' when 'running' then 'running' when 'known' then 'done' end as fares,
           case when pt.state = 'running' then greatest(0, v_nxt - pt.start_week) end as fares_done,
           case when pt.state = 'running' then pt.end_week - pt.start_week end as fares_weeks,
           case when pt.state = 'early' then greatest(1, game.param('ptest_min_flown')::int - coalesce(pt.weeks, 0)) end as fares_in,
           (select coalesce(jsonb_agg(jsonb_build_array(t.week, round((100 * t.share)::numeric, 1)) order by t.week), '[]'::jsonb)
              from tr t where t.route_id = rt.id and t.k <= 26 and t.share is not null) as trend
      from rt
      left join h on h.route_id = rt.id
      left join game.route_knowledge kn on kn.route_id = rt.id
      left join game.ptest_routes(p_airline) pt on pt.route_id = rt.id)
  select coalesce(jsonb_agg(jsonb_build_object(
           'route_id', o.id, 'origin', o.origin, 'dest', o.dest, 'flown', o.flown, 'started', o.started, 'weeks', o.weeks,
           'lost', o.per100, 'lost_week', o.lost_week, 'by', o.by_cause,
           'band', case when o.per100 is null then null when o.per100 < v_g then 'green' when o.per100 <= v_r then 'orange' else 'red' end,
           'fares', o.fares, 'fares_done', o.fares_done, 'fares_weeks', o.fares_weeks, 'fares_in', o.fares_in, 'trend', o.trend)
           order by o.lost_week desc nulls last, o.origin, o.dest), '[]'::jsonb)
    into v_out from o;
  return jsonb_build_object('learns', v_learns, 'pricing', case when v_list then 'list' else 'autopilot' end,
                            'green', v_g, 'red', v_r, 'routes', case when v_learns and not v_list then v_out else '[]'::jsonb end);
end $$;
revoke all on function public.autopilot(uuid, uuid) from public, anon;
grant execute on function public.autopilot(uuid, uuid) to authenticated, service_role;

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 12. How well autopilot knows a route\n'
  || E'The look-up selling gives every route not_knowing_the_market: the rupees in every 100 its last four flown flight weeks lost through the forecast, the price estimate and rivals'' fares seen late, taken together; what that is in money a week; a band (green under 3, orange 3 to 10, red over 10); the flight weeks flown; and what the forecast started from (none: a rough guess; quick or full: a route study).\n'
  || E'- Red or orange on a route in its first two months is the price of learning it; say so, and do not call it a fault. It falls as the route flies.\n'
  || E'- Red on a route flown for three months or more is a problem worth naming: look at its gap by cause. If the forecast leads, something changed that autopilot has not caught up with, or a festival is ahead: a forecast for those flight weeks (set_forecast) is the lever, and only with a reason from the data.\n'
  || E'- A route that started from none and is red: a route study would have cut its first weeks'' loss. Recommend a study (route_study) before the next route opens, not for a route already flown for months.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""

PATCHES = [
    ('public.consultant_data', [
        ("""                     'own_forecast_weeks', q.hand) order by q.origin, q.dest), '[]'::jsonb)
""",
         """                     'own_forecast_weeks', q.hand,
                     -- 0066: autopilot's health on the route (public.autopilot)
                     'not_knowing_the_market', (select jsonb_build_object('rupees_lost_in_100', x -> 'lost', 'a_week', x -> 'lost_week', 'band', x -> 'band',
                                                                          'forecast_started_from', x -> 'started')
                                                  from jsonb_array_elements(public.autopilot(v_a) -> 'routes') x where (x ->> 'route_id')::uuid = q.id)
                     ) order by q.origin, q.dest), '[]'::jsonb)
"""),
    ]),
]

TAIL = ""
