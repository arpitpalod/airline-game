# Migration 0070: connections sell again on city pairs nobody flies nonstop (spec 14.58; the owner's yes of 12 Dec 2026).
# A GAME RULE CHANGES: since the second engine (0052) a connection could only be sold on a city pair that some airline
# flew nonstop that week; now a pair reached by connection only has a market of its own, as in the first engine.
HEAD = r"""-- 0070: connections sell again on city pairs nobody flies nonstop (spec 14.58).
--
-- What was wrong. The second engine (0052) builds a market for every city pair and flight week that has a nonstop
-- flight on sale (pg_temp._m2 from pg_temp._r2), and a connection must find its city pair among them (pg_temp._cn2
-- joins pg_temp._m2 in game.rm_sell). A pair that an airline connects through its hub, and that nobody flies direct,
-- had no market: the connection was never offered and its travellers never asked. The first engine (0039) built each
-- market from nonstops, connections and outside airlines together, so it sold them.
--
-- The rule now. A city pair and flight week that no airline flies nonstop, but that some airline connects with two
-- of its routes through one airport (both selling connections, each leg conn_min_leg_km or longer, the way round
-- within conn_calc_detour times direct: the limits game.rm_sell already uses), gets a market like any other: the
-- pair's travellers for that week by the same season, growth, festivals, hidden demand, weekly swing and price
-- sensitivity; they choose between the connections on offer and not flying. Nothing else changes: how a connection is
-- priced (each route's share of its own Saver fare), the seats open to it and the travellers' dislike of a stop and a
-- detour are as they were.
--
--   pg_temp._cm            those city pairs and flight weeks (made in game.rm_setup before the markets), with the week
--                          the connection could first be sold (both legs listed): travellers who would have booked
--                          before then book in that week, as on a nonstop's first week on sale
--   pg_temp._m2.conly      true on such a market
--   game.rm_attract        a market with no nonstop: the offers are the connections and the outside airlines
--   public.connection_quote  keeps those markets when it cuts its run down to the route's own, and asks for the pairs
--                          the route would reach whatever its setting now (the transaction-local setting
--                          game.conn_as_if, read by game.rm_setup; the engine itself never sets it)
--
-- Only the flight weeks at most conn_only_weeks (G, 16) ahead get such a market: thin connections are bought late, and
-- a year of flight weeks for every pair a hub could join would more than double the engine's work (measured: a
-- 200-day season in 2,653 seconds against 1,128). Nobody is lost by it: when a flight week comes inside the window, the
-- travellers who would have booked earlier book that week (the rule a nonstop's first week on sale already has).
--
-- The fingerprint changes (tools/pgtest/FINGERPRINT). The previews that sell no connections (rm_preview, lever_quote)
-- drop these markets as before.

insert into public.game_params (key, num, note) values
('conn_only_weeks', 16, 'a city pair nobody flies nonstop is sold by connection from this many weeks before the flight week; who would have booked earlier books then (0070)');
"""

PATCHES = [
    ('game.rm_setup', [
        ("""  v_pt float8 := game.param('ptest_pct')::float8; v_pe float8 := game.param('ptest_err')::float8;   -- 0063
""",
         """  v_pt float8 := game.param('ptest_pct')::float8; v_pe float8 := game.param('ptest_err')::float8;   -- 0063
  v_cw int := greatest(1, game.param('conn_only_weeks'))::int;   -- 0070: how far ahead a pair with no nonstop is sold by connection
"""),
        # the city pairs reached by connection only, before price beliefs, events and markets are made
        ("""  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx from (select distinct a, b from pg_temp._cap) q;
""",
         """  -- 0070: city pairs nobody flies nonstop in a flight week that an airline connects with two of its routes through one
  -- airport (the limits of game.rm_sell's connections), for the flight weeks at most conn_only_weeks ahead;
  -- listed = the week such a connection could first be sold
  drop table if exists pg_temp._cm;
  create temp table _cm on commit drop as
  with legs as materialized (
    select c.airline_id, c.week, h.hub, case when c.a = h.hub then c.b else c.a end as far, m.km::float8 as km, x.listed
      from pg_temp._cap c
      join public.route_plans p on p.route_id = c.route_id
       and (p.network or p.route_id::text = current_setting('game.conn_as_if', true))   -- a quote asks for one route as if it sold them
      join public.route_weeks x on x.route_id = c.route_id and x.week = c.week
      join public.markets m on m.a = c.a and m.b = c.b
      cross join lateral (values (c.a), (c.b)) h(hub)
     where m.km >= g.conn_min_leg_km and c.week - v_w < v_cw),
  ns as materialized (   -- the city pairs and weeks with a nonstop on sale
    select distinct c.a, c.b, c.week from pg_temp._cap c join public.route_weeks x on x.route_id = c.route_id and x.week = c.week
     where c.week - v_w < v_cw),
  pairs as (
    select m.a, m.b, l1.week, greatest(l1.listed, l2.listed) as listed
      from legs l1
      join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
      join public.markets m on m.a = l1.far and m.b = l2.far
     where l1.km + l2.km <= g.conn_calc_detour * m.km)
  select p.a, p.b, p.week, min(p.listed) as listed
    from pairs p left join ns on ns.a = p.a and ns.b = p.b and ns.week = p.week
   where ns.a is null
   group by p.a, p.b, p.week;

  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx
    from (select distinct a, b from pg_temp._cap union select a, b from pg_temp._cm) q;
"""),
        ("""    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b) q
""",
         """    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b
          union select cm.a, cm.b, cm.week, m.intl from pg_temp._cm cm join public.markets m on m.a = cm.a and m.b = cm.b) q
"""),
        ("""    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening
      from pg_temp._r2 r group by r.a, r.b, r.week),
""",
         """    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening, false as conly
      from pg_temp._r2 r group by r.a, r.b, r.week
    union all   -- 0070: and the city pairs reached by connection only
    select cm.a, cm.b, cm.week, cm.week - v_w, m.intl, cm.listed = v_w or cm.week - v_w = v_cw - 1, true
      from pg_temp._cm cm join public.markets m on m.a = cm.a and m.b = cm.b),
"""),
        ("""    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, m.n_biz::float8 as nb,""",
         """    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, mk.conly, m.n_biz::float8 as nb,"""),
        ("""         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0   -- 0057: and when the week's selling began
""",
         """         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0,  -- 0057: and when the week's selling began
         sf.conly                                              -- 0070: nobody flies it nonstop that week: connections only
"""),
        ("""        from (select distinct a, b from pg_temp._r2) q
""",
         """        from (select distinct a, b from pg_temp._r2 union select a, b from pg_temp._cm) q
"""),
    ]),
    ('game.rm_attract', [
        ("""  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)
""",
         """  -- 0070: a city pair nobody flies nonstop: the offers are the connections and the outside airlines
  update pg_temp._m2 q set sbt = q.cb_ + q.ob_, slt = q.cl + q.ol, sut = q.cu + q.ou where q.conly;
  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)
"""),
    ]),
    # the quote of 0069 cut its markets down to those with a nonstop, as the engine then did
    ('public.connection_quote', [
        ("""  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
""",
         """  -- 0070: the city pairs this route would reach by connection only are markets too, whatever its setting now
  perform set_config('game.conn_as_if', p_route::text, true);
  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
"""),
        ("""    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
""",
         """    delete from pg_temp._m2 q where not q.conly   -- 0070: a city pair reached by connection only stays
       and not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
"""),
    ]),
]

TAIL = r"""
-- ---------- the consultant's playbook, version 9 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 15. Connections where nobody flies direct\n\n'
  || 'A connection over two of the airline''s routes through one airport is also sold on a city pair that no airline flies nonstop. There the only rival is not flying at all, so such pairs bring connecting travellers that a pair with a nonstop on it often will not. When advising on a hub, look at the city pairs it joins that have no nonstop (the hub study lists the connecting markets), and remember that both routes must sell connections.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""
