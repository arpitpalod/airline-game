# Migration 0045: the first playtest fixes on the server (findings 1, 6, 7 and 9 of 30 Nov 2026). Built with tools/fnpatch.py.
HEAD = """-- Migration 0045: playtest fixes (spec 14.36; the owner's findings 1, 6, 7 and 9 of 30 Nov 2026). No rule changes.
--
-- 1. ops_preview: each operating style's on-time now comes from the schedules it would give (hours against each
--    aircraft's window, as the day engine counts it), not from the airline's on-time plus the style's points; and it
--    names the aircraft a style would push past their window ('over_list': registration, hours, window).
-- 6, 7. public.cut_quote (new, read-only): before a schedule change, what it would cut from flights already sold:
--    flights, booked passengers who lose their seats, those within the region's notice (compensation) and the money.
--    For a rotation change, a refit (time on the ground, then the new cabin) and an aircraft leaving the fleet.
-- 9. hub_study: only for an airport in the world's home region (where a base can open); a foreign airport is refused
--    before any money is taken.
"""
PATCHES = [
    ('public.ops_preview', [
        ("""           'otp', round(least(0.99, greatest(0, ra.otp - cp.otp_delta - cs.otp_delta + cp.otp_delta + s.otp_delta)), 3),""",
         """           -- 0045: on-time from the schedules this style gives (as the day engine counts it), and the aircraft it pushes over
           'otp', round(least(0.99, greatest(0, coalesce(c.otp_sched + cp.otp_delta + s.otp_delta,
                                                          ra.otp - cs.otp_delta + s.otp_delta))), 3),
           'over_list', coalesce(c.over_list, '[]'::jsonb),"""),
        ("""      select sum(floor(7 * a.window_h / (a.h / a.trips)))::int as fit, count(*) filter (where a.h > 7 * a.window_h)::int as over
        from (select r.aircraft_id, max(r.window_h) as window_h, sum(r.trips) as trips,
                     sum(r.trips * 2 * (r.block_h + greatest(v_floor, r.turn_min + s.turn_delta_min) / 60)) as h
                from game.ops_rows(p_airline, v_day, rw.crew_rule) r group by r.aircraft_id) a
       where a.trips > 0) c on true;""",
         """      select sum(floor(7 * a.window_h / (a.h / a.trips)))::int as fit, count(*) filter (where a.h > 7 * a.window_h)::int as over,
             sum(2 * a.trips * (game.param('otp_base') - game.param('otp_util_k') * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15))
               / nullif(sum(2 * a.trips), 0) as otp_sched,
             jsonb_agg(jsonb_build_object('aircraft_id', a.aircraft_id, 'reg', ac.reg, 'hours', round(a.h, 1), 'window', round(7 * a.window_h),
                                          'otp', round(least(0.99, greatest(0, game.param('otp_base') - game.param('otp_util_k')
                                                   * greatest(0, a.h / (7 * a.window_h) - 0.85) / 0.15 + cp.otp_delta + s.otp_delta)), 3))
                       order by a.h / a.window_h desc) filter (where a.h > 7 * a.window_h) as over_list
        from (select r.aircraft_id, max(r.window_h) as window_h, sum(r.trips) as trips,
                     sum(r.trips * 2 * (r.block_h + greatest(v_floor, r.turn_min + s.turn_delta_min) / 60)) as h
                from game.ops_rows(p_airline, v_day, rw.crew_rule) r group by r.aircraft_id) a
        join public.aircraft ac on ac.id = a.aircraft_id
       where a.trips > 0) c on true;"""),
    ]),
    ('public.hub_study', [
        ("""    raise exception 'There is no airport % in this world', p_hub;
  end if;
""",
         """    raise exception 'There is no airport % in this world', p_hub;
  end if;
  -- 0045: a hub is where you can open a base, so only in the world's home region (finding 9)
  if (select home from public.airports where iata = v_hub) is distinct from v_region then
    raise exception 'A hub study is for airports where you can open a base; % is not one. A route study shows a market abroad.', v_hub;
  end if;
"""),
    ]),
]
TAIL = """
create or replace function public.cut_quote(p_airline uuid, p_aircraft uuid, p_kind text, p_route uuid default null,
                                            p_trips integer default null, p_seats_econ integer default null,
                                            p_seats_biz integer default null)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
-- 0045 (findings 6 and 7): what a schedule change would cut from flights already sold, before you make it.
-- p_kind 'rotation': this aircraft flies p_trips round trips a week on p_route; 'refit': it spends refit_days on the
-- ground, then flies with p_seats_econ and p_seats_biz; 'remove': it leaves the fleet (returned or sold).
-- For each flight week on sale from the next week of selling, as the weekly selling counts it (game.sell_seats and
-- game.sell_fly): the seats this aircraft takes away, the passengers booked beyond the seats left (both directions,
-- all refunded), and of those the ones on seats cut within the region's notice, who also get compensation
-- (game.cancel_comp). The change takes effect at the next week of selling, which is when the notice is counted from.
-- An estimate: bookings still move until the flights go. Read-only (PostgREST runs it in a read-only transaction).
declare
  ra public.airlines%rowtype; rw public.worlds%rowtype; rc public.aircraft%rowtype;
  v_d0 int; v_day int; v_w int; v_h int; v_back int; v_notice numeric; v_res jsonb;
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then
    raise exception 'This is not your airline';
  end if;
  if p_kind not in ('rotation', 'refit', 'remove') then raise exception 'Unknown change %', p_kind; end if;
  select * into rw from public.worlds where id = ra.world_id;
  select * into rc from public.aircraft where id = p_aircraft and airline_id = p_airline;
  if not found then   -- given back since (the app asks again after acting): nothing left to cut
    return jsonb_build_object('weeks', 0, 'first_week', null, 'last_week', null, 'flights', 0, 'flights_notice', 0, 'pax', 0,
                              'pax_notice', 0, 'refund_inr', 0, 'comp_inr', 0, 'notice_days', game.wparam(rw.id, 'cancel_notice_days'),
                              'routes', '[]'::jsonb, 'gone', true);
  end if;
  v_d0 := rw.game_day + 1;   -- the next day played; the selling that takes the change runs at the next week start
  v_day := case when (v_d0 - 1) % 7 = 0 then v_d0 else ((v_d0 - 1) / 7 + 1) * 7 + 1 end;
  v_w := game.week_of(v_day); v_h := game.param('sale_weeks')::int;
  v_back := v_d0 + game.param('refit_days')::int;   -- as refit_aircraft sets available_day
  v_notice := game.wparam(rw.id, 'cancel_notice_days');

  with mine as (
    select ro.route_id, ro.weekly_trips::numeric as now_t,
           (case when p_kind = 'remove' then 0
                 when p_kind = 'rotation' and ro.route_id = p_route then greatest(0, coalesce(p_trips, 0))
                 else ro.weekly_trips end)::numeric as new_t
      from public.rotations ro where ro.aircraft_id = rc.id
  ), wk as (
    select x.route_id, x.week, x.seats_e::numeric as seats_e, x.seats_b::numeric as seats_b,
           (x.bk_be + x.bk_l + x.bk_u)::numeric as bk_e, x.bk_b::numeric as bk_b,
           x.rev_e / nullif(x.bk_be + x.bk_l + x.bk_u, 0) as fare_e, x.rev_b / nullif(x.bk_b, 0) as fare_b,
           m.km, r.origin, r.dest, mi.now_t, mi.new_t, (x.week - 1) * 7 + 1 as wstart
      from public.route_weeks x
      join mine mi on mi.route_id = x.route_id
      join public.routes r on r.id = x.route_id
      join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
     where x.week >= v_w and x.week < v_w + v_h and x.flown_e is null
       and coalesce(rc.available_day, 0) <= (x.week - 1) * 7 + 1     -- weeks this aircraft is in now
  ), cut as (
    select w.*,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t
                when p_kind = 'refit' then 0 else greatest(0, w.now_t - w.new_t) end as less_t,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t * rc.seats_econ
                when p_kind = 'refit' then w.now_t * greatest(0, rc.seats_econ - coalesce(p_seats_econ, rc.seats_econ))
                else greatest(0, w.now_t - w.new_t) * rc.seats_econ end as less_e,
           case when p_kind = 'refit' and w.wstart < v_back then w.now_t * rc.seats_biz
                when p_kind = 'refit' then w.now_t * greatest(0, rc.seats_biz - coalesce(p_seats_biz, rc.seats_biz))
                else greatest(0, w.now_t - w.new_t) * rc.seats_biz end as less_b,
           least(7, greatest(0, v_notice - (w.wstart - v_day))) / 7.0 as sh
      from wk w
  ), lost as (
    select c.*, greatest(0, c.bk_e - greatest(0, c.seats_e - c.less_e)) as lost_e,
                greatest(0, c.bk_b - greatest(0, c.seats_b - c.less_b)) as lost_b
      from cut c where c.less_t > 0 or c.less_e + c.less_b > 0
  ), cn as (   -- as game.sell_fly: of those who cannot board, the ones on seats cut within the notice are compensated
    select l.*, least(l.lost_e, l.less_e * l.sh) as cn_e, least(l.lost_b, l.less_b * l.sh) as cn_b from lost l
  ), money as (
    select c.*, 2 * (c.lost_e * coalesce(c.fare_e, 0) + c.lost_b * coalesce(c.fare_b, 0)) as refund,
           2 * (c.cn_e * game.cancel_comp(rw.id, c.km, c.fare_e) + c.cn_b * game.cancel_comp(rw.id, c.km, c.fare_b)) as comp
      from cn c
  )
  select jsonb_build_object(
           'weeks', count(*), 'first_week', min(week), 'last_week', max(week),
           'flights', round(coalesce(sum(2 * less_t), 0), 1),
           'flights_notice', round(coalesce(sum(2 * less_t * sh), 0), 1),
           'pax', round(coalesce(sum(2 * (lost_e + lost_b)), 0)),
           'pax_notice', round(coalesce(sum(2 * (cn_e + cn_b)), 0)),
           'refund_inr', round(coalesce(sum(refund), 0)),
           'comp_inr', round(coalesce(sum(comp), 0)),
           'notice_days', v_notice,
           'routes', (select coalesce(jsonb_agg(jsonb_build_object('route_id', q.route_id, 'origin', q.origin, 'dest', q.dest,
                                                                   'weeks', q.n, 'flights', q.fl, 'pax', q.px, 'comp_inr', q.cc)
                                                order by q.px desc, q.fl desc), '[]'::jsonb)
                        from (select route_id, min(origin) as origin, min(dest) as dest, count(*) as n,
                                     round(sum(2 * less_t), 1) as fl, round(sum(2 * (lost_e + lost_b))) as px, round(sum(comp)) as cc
                                from money group by route_id) q))
    into v_res from money;
  return v_res;
end $$;
grant execute on function public.cut_quote(uuid, uuid, text, uuid, integer, integer, integer) to authenticated, service_role;
"""
