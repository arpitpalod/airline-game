-- Migration 0046: no airline gets a rule others don't: seats between countries (owner, 1 Dec 2026; spec 14.37).
--
-- A player is refused flights beyond the free seats between India and a country with a limit (0028). Since 0033 a
-- computer-run airline was trimmed to them only when it set one rotation (set_rotation, and not at day 0); its whole
-- schedule, laid by game.bot_pack at the start and at every rebalance, was never checked. Now bot_pack trims each route
-- to the free seats as it packs (with bot_equal_rules at 1), and set_rotation trims from day 0 too.
-- At Real limits and World 1's size (10 places) the computer-run airlines use about a quarter of the UAE limit and a sixth
-- of Singapore's, so nothing changes there today; with Tight limits, or as they grow, they now stop where players stop.

-- public.set_rotation
CREATE OR REPLACE FUNCTION public.set_rotation(p_airline uuid, p_aircraft uuid, p_route uuid, p_weekly_trips integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  rc public.aircraft%rowtype;
  rr public.routes%rowtype;
  l record;
  v_issue text;
  v_cc text; v_cname text; v_lim numeric; v_used numeric; v_seats int;
begin
  rw := game.actor(p_airline, false);
  if rw.status not in ('setup', 'running') then raise exception 'This world is not running'; end if;
  select * into rc from public.aircraft where id = p_aircraft and airline_id = p_airline for update;
  if not found or rc.status not in ('delivering', 'active', 'grounded', 'refit') then
    raise exception 'That aircraft is not in your fleet';
  end if;
  select * into rr from public.routes where id = p_route and airline_id = p_airline and status = 'open';
  if not found then raise exception 'That route is not open'; end if;
  if coalesce(p_weekly_trips, 0) = 0 then
    delete from public.rotations where aircraft_id = rc.id and route_id = rr.id;
    return jsonb_build_object('weekly_trips', 0);
  end if;
  if p_weekly_trips not between 1 and 84 then raise exception 'Round trips a week must be between 0 and 84'; end if;
  if rc.base_iata is null or rc.base_iata not in (rr.origin, rr.dest) then
    raise exception 'This aircraft is based at %, which is not on this route', rc.base_iata;
  end if;
  if (select min(runway_class) from public.airports where iata in (rr.origin, rr.dest))
     < (select runway_class from public.aircraft_types where id = rc.type_id) then
    raise exception 'A runway on this route is too short for this aircraft';
  end if;
  select * into l from public.layout_calc(rc.type_id, rc.biz_rows, rc.biz_pitch, rc.econ_pitch, rw.crew_rule);
  v_issue := game.schedule_issue(rc.id, l.range_km, l.min_turn_min, rr.id, p_weekly_trips);
  if v_issue is not null then raise exception '%', v_issue; end if;
  -- 0028: seats between countries. A player may add seats to a country with a limit only while seats are free.
  -- 0033, 0046: a computer-run airline is held to the same free seats (see below), its starting network included.
  select f.country, sl.name into v_cc, v_cname
    from public.airports f join public.seat_limits sl on sl.country = f.country
   where f.iata in (rr.origin, rr.dest) and not f.is_india
     and exists (select 1 from public.airports i where i.iata in (rr.origin, rr.dest) and i.is_india);
  v_lim := case when v_cc is not null then game.seat_limit(rw.id, v_cc) end;
  -- 0033: a computer-run airline trims its flights to the free seats; 0046: from day 0, so its starting network too
  if v_lim is not null and (select is_ai from public.airlines where id = p_airline)
     and game.param('bot_equal_rules') >= 1 then
    v_seats := rc.seats_econ + rc.seats_biz;
    v_used := game.seats_used(rw.id, v_cc) - coalesce((select weekly_trips from public.rotations
                                                         where aircraft_id = rc.id and route_id = rr.id), 0) * v_seats;
    if v_used + p_weekly_trips * v_seats > v_lim then
      p_weekly_trips := least(p_weekly_trips, greatest(0, floor((v_lim - v_used) / v_seats))::int);
      if p_weekly_trips = 0 then
        delete from public.rotations where aircraft_id = rc.id and route_id = rr.id;
        return jsonb_build_object('weekly_trips', 0);
      end if;
    end if;
  end if;
  if v_lim is not null and not (select is_ai from public.airlines where id = p_airline) then
    v_seats := rc.seats_econ + rc.seats_biz;
    v_used := game.seats_used(rw.id, v_cc) - coalesce((select weekly_trips from public.rotations
                                                         where aircraft_id = rc.id and route_id = rr.id), 0) * v_seats;
    if p_weekly_trips * v_seats > coalesce((select weekly_trips from public.rotations where aircraft_id = rc.id and route_id = rr.id), 0) * v_seats
       and v_used + p_weekly_trips * v_seats > v_lim then
      raise exception 'Seats between India and % are full in this world: % of % a week are taken, so % are free (% with this aircraft). Free seats go to whoever flies them first.',
        v_cname, to_char(round(v_used), 'FM999,999,999'), to_char(round(v_lim), 'FM999,999,999'),
        to_char(greatest(0, round(v_lim - v_used)), 'FM999,999,999'),
        case when floor((v_lim - v_used) / v_seats) = 1 then '1 round trip' else greatest(0, floor((v_lim - v_used) / v_seats)) || ' round trips' end;
    end if;
  end if;
  insert into public.rotations (aircraft_id, route_id, weekly_trips) values (rc.id, rr.id, p_weekly_trips)
    on conflict (aircraft_id, route_id) do update set weekly_trips = excluded.weekly_trips;
  return jsonb_build_object('weekly_trips', p_weekly_trips);
end $function$;

-- game.bot_pack
CREATE OR REPLACE FUNCTION game.bot_pack(p_airline uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  grp record; r record;
  v_ids uuid[]; v_cap float8[]; v_left int; v_k int; v_short int := 0;
  v_world uuid := (select world_id from public.airlines where id = p_airline);
  v_seats int; v_cc text; v_lim numeric; v_free int;
begin
  for grp in select distinct p.base, p.type_id, p.biz_rows, coalesce(p.biz_pitch, 0) as bp, p.econ_pitch
               from game.bot_plan p where p.airline_id = p_airline loop
    v_ids := array(select x.id from public.aircraft x
                    where x.airline_id = p_airline and x.status in ('active', 'grounded') and x.base_iata = grp.base
                      and x.type_id = grp.type_id and x.biz_rows = grp.biz_rows and coalesce(x.biz_pitch, 0) = grp.bp
                      and x.econ_pitch = grp.econ_pitch
                    order by (x.status = 'grounded'), x.id);
    v_cap := array_fill(1.0::float8, array[greatest(1, coalesce(array_length(v_ids, 1), 0))]);
    v_seats := (select x.seats_econ + x.seats_biz from public.aircraft x where x.id = v_ids[1]);
    delete from public.rotations where aircraft_id = any (v_ids);
    for r in
      select p.route_id, p.trips, game.bot_fit(p.type_id, p.biz_rows, p.biz_pitch, p.econ_pitch, m.km) as fit
        from game.bot_plan p join public.routes rt on rt.id = p.route_id
        join public.markets m on m.a = least(rt.origin, rt.dest) and m.b = greatest(rt.origin, rt.dest)
       where p.airline_id = p_airline and p.base = grp.base and p.type_id = grp.type_id and p.biz_rows = grp.biz_rows
         and coalesce(p.biz_pitch, 0) = grp.bp and p.econ_pitch = grp.econ_pitch and p.trips > 0
       order by p.trips::float8 / greatest(1, game.bot_fit(p.type_id, p.biz_rows, p.biz_pitch, p.econ_pitch, m.km)) desc, p.route_id
    loop
      delete from public.rotations where route_id = r.route_id;   -- any other aircraft that flew it before
      v_left := r.trips;
      -- 0046: seats between countries, as for a player: no more flights than the free seats (the starting network too)
      v_cc := null;
      select f.country into v_cc
        from public.routes rt join public.airports f on f.iata in (rt.origin, rt.dest)
        join public.seat_limits sl on sl.country = f.country
       where rt.id = r.route_id and not f.is_india
         and exists (select 1 from public.airports i where i.iata in (rt.origin, rt.dest) and i.is_india);
      v_lim := case when v_cc is not null then game.seat_limit(v_world, v_cc) end;
      if v_lim is not null and v_seats > 0 and game.param('bot_equal_rules') >= 1 then
        v_free := greatest(0, floor((v_lim - game.seats_used(v_world, v_cc)) / v_seats))::int;
        if v_free < v_left then
          update game.bot_plan set trips = v_free where route_id = r.route_id;   -- trimmed, not short of aircraft
          v_left := v_free;
        end if;
      end if;
      for i in 1..coalesce(array_length(v_ids, 1), 0) loop
        exit when v_left = 0;
        v_k := least(v_left, floor(v_cap[i] * r.fit + 1e-6)::int);
        if v_k >= 1 then
          insert into public.rotations (aircraft_id, route_id, weekly_trips) values (v_ids[i], r.route_id, v_k);
          v_cap[i] := v_cap[i] - v_k::float8 / r.fit;
          v_left := v_left - v_k;
        end if;
      end loop;
      if v_left > 0 then
        update game.bot_plan set trips = trips - v_left where route_id = r.route_id;
        v_short := v_short + v_left;
      end if;
    end loop;
  end loop;
  return v_short;
end $function$;
