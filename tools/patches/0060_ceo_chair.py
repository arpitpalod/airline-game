# Migration 0060: the CEO's chair (new function, in HEAD), the owner check of public.markets_seen, and game.tick's hourly call once.
HEAD = r"""-- 0060: the CEO's chair, its first three parts (spec 14.48; section 21, stage 3, first merge).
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
"""

PATCHES = [
    ('public.markets_seen', [
        (r"""  if not found or not (a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin)) then
    raise exception 'Not your airline'; end if;""",
         r"""  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;"""),
    ]),
    ('game.tick', [
        (r"""  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
""",
         r"""  if extract(minute from now())::int = 23 then perform game.history_call(); end if;   -- 0055: once an hour, old week-by-week detail to files
"""),
    ]),
]

TAIL = ""
