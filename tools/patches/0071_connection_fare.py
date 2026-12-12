# Migration 0071: a connection's fare sits under the city pair's own fare; pairs nobody flies direct sell a year ahead;
# the way round may be at most 1.7 times direct (spec 14.59; the owner's words of 12 Dec 2026, 23:04 IST).
HEAD = r"""-- 0071: three rules for connections change (spec 14.59; the owner, 12 Dec 2026, 23:04 IST).
--
-- 1. WHAT A CONNECTION COSTS ("Shall I change the connection fare so it sits below the city pair's own fare: yes").
--    Before: each of the two routes charged its setting (conn_pct) of its OWN Saver fare, and two fares came to 1.33 to
--    1.54 times what flying the pair direct costs, so no setting undercut a nonstop (14.58).
--    Now: the connection sells at the two routes' settings (their average) of THE CITY PAIR'S OWN FARE:
--      - the cheapest fare on sale that day among the nonstops on the pair with seats left (Saver, or Flexi once
--        Saver has closed), whoever flies them; or
--      - where nobody flies the pair, its reference fare at the world's fare level.
--    The money is shared between the two routes in proportion to their own Saver fares that day, and the connection
--    is open only while each route's share covers what a seat on it is worth (its bid price) and its seats for
--    connecting travellers are not used up: both as before. So a setting of 0.8 now means "20% under flying direct".
--    route_plans.conn_pct keeps its name, its limits (conn_pct_min, conn_pct_max) and every airline's stored value;
--    the computer-run airlines move theirs by the same rule as before (game.bot_network).
-- 2. A YEAR AHEAD ("make it same as the markets. One year prior selling"). 0070 sold a pair nobody flies direct only
--    16 weeks ahead (conn_only_weeks); that limit and its game value go: such a pair is on sale for every flight week
--    its two routes are.
-- 3. THE WAY ROUND ("connection distance can't be more than 1.7 times the direct distance"): conn_calc_detour 2.5 -> 1.7.
--
-- Also: the hub study prices a connection the new way (hub_study_conn_pct of the pair's reference fare), and
-- set_network's refusal says what the setting now means. The fingerprint changes.

update public.game_params set num = 1.7, note = 'a connection is offered only while its two flights together are at most this many times the direct distance (0039; 1.7 since 0071, the owner''s limit)' where key = 'conn_calc_detour';
delete from public.game_params where key = 'conn_only_weeks';
update public.game_params set note = 'the lowest a route''s connection setting may be: the connection''s fare as a share of the city pair''s own fare (0039; of the pair''s fare since 0071)' where key = 'conn_pct_min';
update public.game_params set note = 'the highest a route''s connection setting may be (0039; of the pair''s fare since 0071)' where key = 'conn_pct_max';
update public.game_params set note = 'a hub study prices each connection at this share of the city pair''s reference fare (0040; of the pair''s fare since 0071)' where key = 'hub_study_conn_pct';

update public.conn_options set line = 'Connecting travellers pay 10% less than flying direct and get 1 seat in 10' where key = 'locals';
update public.conn_options set line = 'Connecting travellers pay 20% less than flying direct and get 3 seats in 10' where key = 'balanced';
update public.conn_options set line = 'Connecting travellers pay 30% less than flying direct and get 6 seats in 10' where key = 'feed';
"""

NEW_P = "(r1.cpct + r2.cpct) / 2 * c.pfare"
PRICING = [
    # the two routes' fares and the world's fare level, for the pair's own fare
    ("select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far\n",
     "select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far, s.rp / s.ref as fi\n"),
    ("(l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,\n",
     "(l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,\n"
     "         m.ref_fare::float8 * l1.fi as pfare, l1.hub,   -- 0071: the pair's own fare (its reference fare at the world's fare level until a nonstop is found below)\n"),
    ("update pg_temp._cn2 c set p1 = r1.cpct * r1.ps, p2 = r2.cpct * r2.ps,\n",
     "-- 0071: the pair's own fare is the cheapest fare on sale today among its nonstops with seats left, whoever flies them\n"
     "  update pg_temp._cn2 c set pfare = n.fare\n"
     "    from (select a, b, week, min(case when sopen then ps else pf end) as fare from pg_temp._r2\n"
     "           where cap_e - s_e > 0.5 group by a, b, week) n\n"
     "   where n.a = c.a and n.b = c.b and n.week = c.week;\n"
     "  -- the connection sells at the two routes' settings of that fare, shared between them by their own fares\n"
     "  update pg_temp._cn2 c set p1 = " + NEW_P + " * r1.ps / (r1.ps + r2.ps), p2 = " + NEW_P + " * r2.ps / (r1.ps + r2.ps),\n"),
    ("open_ = r1.cpct * r1.ps >= r1.bpe and r2.cpct * r2.ps >= r2.bpe\n",
     "open_ = " + NEW_P + " * r1.ps / (r1.ps + r2.ps) >= r1.bpe and " + NEW_P + " * r2.ps / (r1.ps + r2.ps) >= r2.bpe\n"),
]

PATCHES = [
    ('game.rm_setup', [
        ("""  v_cw int := greatest(1, game.param('conn_only_weeks'))::int;   -- 0070: how far ahead a pair with no nonstop is sold by connection
""", ""),
        ("""     where m.km >= g.conn_min_leg_km and c.week - v_w < v_cw),
""", """     where m.km >= g.conn_min_leg_km),
"""),
        ("""    select distinct c.a, c.b, c.week from pg_temp._cap c join public.route_weeks x on x.route_id = c.route_id and x.week = c.week
     where c.week - v_w < v_cw),
""", """    select distinct c.a, c.b, c.week from pg_temp._cap c join public.route_weeks x on x.route_id = c.route_id and x.week = c.week),
"""),
        ("""    select cm.a, cm.b, cm.week, cm.week - v_w, m.intl, cm.listed = v_w or cm.week - v_w = v_cw - 1, true
""", """    select cm.a, cm.b, cm.week, cm.week - v_w, m.intl, cm.listed = v_w, true
"""),
        ("""  -- airport (the limits of game.rm_sell's connections), for the flight weeks at most conn_only_weeks ahead;
""", """  -- airport (the limits of game.rm_sell's connections), for every flight week the two routes are on sale (0071);
"""),
    ]),
    ('game.rm_sell', PRICING),
    ('public.connection_quote', PRICING),
    ('public.hub_study', [
        ("game.param('hub_study_conn_pct') * (s1.ref + s2.ref) / mk.ref_fare as pf,",
         "game.param('hub_study_conn_pct')::float8 as pf,   -- 0071: of the city pair's own fare"),
    ]),
    ('public.set_network', [
        ("raise exception 'A connection pays the route % to % of its own fare',",
         "raise exception 'A connection sells for % to % of what flying direct costs',"),
    ]),
]

TAIL = r"""
-- ---------- the register and the playbook ----------
update public.player_actions
   set does = replace(replace(does,
     'conn_pct: the share of the route''s own fare a connecting traveller pays for this leg',
     'conn_pct: what a connecting traveller pays as a share of what flying the city pair direct costs (the cheapest nonstop there, or the pair''s reference fare where nobody flies it); where the two routes of a connection differ, their average; the money is shared between the two routes'),
     'More travellers on thin routes and fuller aircraft',
     'A route takes a connecting traveller only while its share of the fare covers what the seat is worth. More travellers on thin routes and fuller aircraft')
 where fn = 'set_network';

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 16. What a connection costs (this replaces what sections 14 and 15 say about its price)\n\n'
  || 'A connection sells at the route''s setting (Locals first 90%, Balanced 80%, Feed the network 70%) of what flying the city pair direct costs: the cheapest nonstop on that pair, or the pair''s reference fare where nobody flies it. Where its two routes have different settings the connection takes their average. The money is shared between the two routes by their own fares, and a route takes the traveller only while its share covers what a seat is worth and its seats for connecting travellers last. So a deeper cut fills flights that would leave with empty seats and does nothing on flights that fill by themselves. A connection may be at most 1.7 times as long as flying direct, and is on sale as far ahead as its two routes. Advise Feed the network on routes that fly with seats to spare, Locals first or Nonstop only on routes that turn travellers away.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""
