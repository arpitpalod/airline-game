# Migration 0046: a computer-run airline's starting network also fits the seats between countries. Built with tools/fnpatch.py.
HEAD = """-- Migration 0046: no airline gets a rule others don't: seats between countries (owner, 1 Dec 2026; spec 14.37).
--
-- A player is refused flights beyond the free seats between India and a country with a limit (0028). Since 0033 a
-- computer-run airline was trimmed to them only when it set one rotation (set_rotation, and not at day 0); its whole
-- schedule, laid by game.bot_pack at the start and at every rebalance, was never checked. Now bot_pack trims each route
-- to the free seats as it packs (with bot_equal_rules at 1), and set_rotation trims from day 0 too.
-- At Real limits and World 1's size (10 places) the computer-run airlines use about a quarter of the UAE limit and a sixth
-- of Singapore's, so nothing changes there today; with Tight limits, or as they grow, they now stop where players stop.
"""
PATCHES = [
    ('public.set_rotation', [
        ("""  -- 0028: seats between countries. A player may add seats to a country with a limit only while seats are free; the
  -- computer-run airlines (incumbents) are counted but never refused.""",
         """  -- 0028: seats between countries. A player may add seats to a country with a limit only while seats are free.
  -- 0033, 0046: a computer-run airline is held to the same free seats (see below), its starting network included."""),
        ("""  -- 0033: a computer-run airline trims its flights to the free seats (its starting network excepted)
  if v_lim is not null and (select is_ai from public.airlines where id = p_airline) and rw.game_day > 0
     and game.param('bot_equal_rules') >= 1 then""",
         """  -- 0033: a computer-run airline trims its flights to the free seats; 0046: from day 0, so its starting network too
  if v_lim is not null and (select is_ai from public.airlines where id = p_airline)
     and game.param('bot_equal_rules') >= 1 then"""),
    ]),
]
PATCHES.append(('game.bot_pack', [
    ("""  v_ids uuid[]; v_cap float8[]; v_left int; v_k int; v_short int := 0;
begin""",
     """  v_ids uuid[]; v_cap float8[]; v_left int; v_k int; v_short int := 0;
  v_world uuid := (select world_id from public.airlines where id = p_airline);
  v_seats int; v_cc text; v_lim numeric; v_free int;
begin"""),
    ("""    v_cap := array_fill(1.0::float8, array[greatest(1, coalesce(array_length(v_ids, 1), 0))]);""",
     """    v_cap := array_fill(1.0::float8, array[greatest(1, coalesce(array_length(v_ids, 1), 0))]);
    v_seats := (select x.seats_econ + x.seats_biz from public.aircraft x where x.id = v_ids[1]);"""),
    ("""      delete from public.rotations where route_id = r.route_id;   -- any other aircraft that flew it before
      v_left := r.trips;""",
     """      delete from public.rotations where route_id = r.route_id;   -- any other aircraft that flew it before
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
      end if;"""),
]))
TAIL = ""
