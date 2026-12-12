# Migration 0069: connections as a route's second card, with each setting's money shown before it is chosen (the closing
# list's 4c; spec 14.57). public.connection_quote is built from public.lever_quote's current definition (the selling loop
# and the side-by-side cases) and the connection step of game.rm_sell, taken as they stand. No game rule changes.
NEEDS = ['public.lever_quote', 'game.rm_sell']

HEAD = r"""-- 0069: connections as a route's second card, with each setting's money shown first (spec 14.57; the closing list of
-- section 23, 4c; section 21: "Who gets the seat? Feed the network, balanced, locals first").
--
--  * public.conn_options (G): the named settings the card offers. Each is a pair of the two values public.set_network
--    has taken since 0039 (what a connecting traveller pays the route, as a share of its own fare, and the share of its
--    seats open to them), or connections off. Balanced is the pair a player's route has had by default since 0039.
--  * public.connection_quote(airline, route): the route's next four flight weeks sold forward until they fly, once for
--    each setting side by side in one run, together with the airline's other routes through the route's two ends and the
--    markets between their far ends, every airline on them included. It gives each setting's ticket money on this route
--    and on the airline's other routes in the run, the connecting travellers and the travellers turned away. It changes
--    nothing. As every quote since 0064 it sells to the travellers the airline's own autopilot expects.
--  * Nothing changes in the engine or in public.set_network: the card saves a setting through it.

create table public.conn_options (   -- (G)
  key        text primary key,
  sort       integer not null,
  name       text not null,
  line       text not null,      -- one line under the name on the card
  network    boolean not null,   -- connections on
  conn_pct   numeric,            -- what a connecting traveller pays the route, as a share of its own fare
  conn_share numeric             -- the share of the route's seats open to connecting travellers
);
alter table public.conn_options enable row level security;
grant select on public.conn_options to authenticated;
create policy read_all on public.conn_options for select to authenticated using (true);
insert into public.conn_options (key, sort, name, line, network, conn_pct, conn_share) values
('nonstop',  1, 'Nonstop only',     'No connecting travellers on this route',                                        false, null, null),
('locals',   2, 'Locals first',     'Connecting travellers get 1 seat in 10 and pay 90% of this route''s fare',      true,  0.90, 0.10),
('balanced', 3, 'Balanced',         'Connecting travellers get 3 seats in 10 and pay 80% of this route''s fare',     true,  0.80, 0.30),
('feed',     4, 'Feed the network', 'Connecting travellers get 6 seats in 10 and pay 70% of this route''s fare',     true,  0.70, 0.60);
"""

TAIL = r"""
revoke all on function public.connection_quote(uuid, uuid) from public, anon;
grant execute on function public.connection_quote(uuid, uuid) to authenticated, service_role;

-- ---------- the register ----------
insert into public.player_actions (fn, title, does, say, fields, consultant, why_not, sort) values
('connection_quote', 'What each connections setting would bring', 'Sells a route''s next four flight weeks forward under each connections setting, with the airline''s other routes through its two ends. Changes nothing.', null, '[]'::jsonb, false, 'a quote: it prices a choice and changes nothing', 36);
update public.player_actions
   set does = does || ' The app offers four settings and shows what each would bring before one is saved: Nonstop only (on false); Locals first (conn_pct 0.9, conn_share 0.1); Balanced (0.8, 0.3); Feed the network (0.7, 0.6). Recommend one of the four.'
 where fn = 'set_network';
do $$ begin
  if exists (select 1 from game.register_gaps()) then
    raise exception 'the register is missing: %', (select string_agg(g::text, ', ') from game.register_gaps() g); end if;
end $$;

-- ---------- the consultant's playbook, version 8 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 14. Connections over a route\n\n'
  || 'Each route has one of four connections settings (set_network; the look-up actions lists them). Connecting travellers fill seats that would fly empty and bring money to the airline''s other routes through the same airport; on a full route they take seats from local travellers who pay more. '
  || 'Read the look-up chair for the route: connecting travellers carried, local travellers turned away, and how full it flew. A route that turns local travellers away while carrying many connecting ones wants Locals first or Nonstop only; a route flying with empty seats beside a busy partner route wants Balanced or Feed the network. The player sees what each setting would bring on the route''s card before saving, so name the setting and the two figures that led you to it.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""


def BUILD(defs):
    src = defs['public.lever_quote']
    sell = defs['game.rm_sell']

    def rep(old, new):
        nonlocal src
        n = src.count(old)
        assert n == 1, f'{n} times: {old[:90]}'
        src = src.replace(old, new)

    def cut(start, end, new):
        """Replace from the one place `start` begins to the end of the next `end` after it."""
        nonlocal src
        assert src.count(start) == 1, start[:90]
        i = src.index(start)
        j = src.index(end, i) + len(end)
        src = src[:i] + new + src[j:]

    def take(start, end):
        """The engine's own text from the one place `start` begins to the end of the next `end` after it."""
        assert sell.count(start) == 1, start[:90]
        i = sell.index(start)
        return sell[i:sell.index(end, i) + len(end)]

    # the connection step of a week's selling, as game.rm_sell has it: the list of connections on sale, then their fares,
    # whether each is open, and their pull on the markets they serve
    cn2 = take("  drop table if exists pg_temp._cn2;\n", "   where l1.km + l2.km <= g.conn_calc_detour * m.km;\n")
    price = take("  update pg_temp._cn2 c set p1 = r1.cpct * r1.ps,", "   where s.a = q.a and s.b = q.b and s.week = q.week;\n")

    rep("FUNCTION public.lever_quote(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer)",
        "FUNCTION public.connection_quote(p_airline uuid, p_route uuid)")
    rep("  v_c int; v_f float8; v_km float8;\n", "  v_c int; v_km float8; v_now text; v_keys text[]; v_me text;\n")
    cut("  if p_weeks is null or (select count(distinct x)", "raise exception 'Fares are on the price list: let autopilot move them first'; end if;\n", "")
    cut("  select min(x), max(x) into v_w0, v_w1 from unnest(p_weeks) x;\n", "raise exception 'That week is not on sale yet'; end if;\n",
        "  v_w0 := v_v0; v_w1 := v_v0 + 3;   -- the next four flight weeks, sold until they fly\n")
    cut("  select array_agg(distinct m.a || '-' || m.b) into v_markets\n", "  if v_markets is null then return '[]'; end if;\n", "")
    rep("  select * into g from pg_temp._g;\n",
        "  select * into g from pg_temp._g;\n"
        "  -- In the run: the route's own market, its partners' (the airline's other open routes through either of its ends that\n"
        "  -- sell connections, where the two legs make a connection by the engine's rule) and the markets between their far ends.\n"
        "  select least(r.origin, r.dest) || '-' || greatest(r.origin, r.dest) into v_me from public.routes r where r.id = p_route;\n"
        "  with me as (select r.id, r.origin, r.dest, m.km::float8 as km from public.routes r\n"
        "                join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route),\n"
        "  pr as (\n"
        "    select case when me.origin = h.hub then me.dest else me.origin end as far0,\n"
        "           case when o.origin = h.hub then o.dest else o.origin end as far1, me.km as km0, mo.km::float8 as km1,\n"
        "           least(o.origin, o.dest) || '-' || greatest(o.origin, o.dest) as mkt\n"
        "      from me cross join lateral (values (me.origin), (me.dest)) h(hub)\n"
        "      join public.routes o on o.airline_id = p_airline and o.status = 'open' and o.id <> me.id and h.hub in (o.origin, o.dest)\n"
        "      join public.route_plans op on op.route_id = o.id and op.network\n"
        "      join public.markets mo on mo.a = least(o.origin, o.dest) and mo.b = greatest(o.origin, o.dest)\n"
        "     where me.km >= g.conn_min_leg_km and mo.km >= g.conn_min_leg_km),\n"
        "  od as (\n"
        "    select pr.mkt, m.a || '-' || m.b as odm\n"
        "      from pr join public.markets m on m.a = least(pr.far0, pr.far1) and m.b = greatest(pr.far0, pr.far1)\n"
        "     where pr.far0 <> pr.far1 and pr.km0 + pr.km1 <= g.conn_calc_detour * m.km)\n"
        "  select array_agg(distinct y.x) into v_markets from (select od.mkt as x from od union select od.odm from od) y;\n"
        "  if v_markets is null then   -- no connection can be made over this route: nothing to choose\n"
        "    return jsonb_build_object('none', true,\n"
        "      'others', (select count(*) from public.routes o join public.routes me on me.id = p_route\n"
        "                  where o.airline_id = p_airline and o.status = 'open' and o.id <> me.id\n"
        "                    and (me.origin in (o.origin, o.dest) or me.dest in (o.origin, o.dest))));\n"
        "  end if;\n"
        "  v_markets := v_markets || v_me;\n")
    rep("bumped float8, comp float8) on commit drop;", "bumped float8, comp float8, cx float8) on commit drop;")
    # every market in the run stays, with every airline on it
    cut("    delete from pg_temp._r2 z where not exists (\n", "    delete from pg_temp._r2 where not (week = any (p_weeks));\n",
        "    delete from pg_temp._r2 where week < v_w0 or week > v_w1;\n"
        "    -- nothing of the route flies in those four weeks (before its first flights): nothing to quote yet\n"
        "    if not exists (select 1 from pg_temp._r2 where route_id = p_route) then\n"
        "      return jsonb_build_object('none', true, 'wait', true); end if;\n")
    # in place of the forecast's four cases: one case a setting
    cut("    -- The four cases sell side by side in this one run,", "    update pg_temp._r2 set infl = infl / v_f where week / 1000 in (2, 3);\n",
        "    -- connections sold in the weeks ahead count against a route's share of seats for them (the engine reads them\n"
        "    -- again each week; here they are added to what was sold before the run)\n"
        "    alter table pg_temp._r2 add column cx0 float8;\n"
        "    update pg_temp._r2 set cx0 = s_cx;\n"
        "    -- One case a setting (public.conn_options, in its order), side by side in this one run, each on week numbers of\n"
        "    -- its own (case k: the week + 1000 k; the engine's steps use a flight week only as a key, and its weeks to go\n"
        "    -- from n). Only this route's setting differs between the cases.\n"
        "    select array_agg(o.key order by o.sort) into v_keys from public.conn_options o;\n"
        "    for v_c in 1..array_length(v_keys, 1) - 1 loop\n"
        "      drop table if exists pg_temp._rk;\n"
        "      drop table if exists pg_temp._mk;\n"
        "      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;\n"
        "      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;\n"
        "      update pg_temp._rk set week = week + 1000 * v_c;\n"
        "      update pg_temp._mk set week = week + 1000 * v_c;\n"
        "      insert into pg_temp._r2 select * from pg_temp._rk;\n"
        "      insert into pg_temp._m2 select * from pg_temp._mk;\n"
        "    end loop;\n"
        "    update pg_temp._r2 r set nw = o.network, cpct = coalesce(o.conn_pct, r.cpct)::float8, cshare = coalesce(o.conn_share, r.cshare)::float8\n"
        "      from (select c.network, c.conn_pct, c.conn_share, row_number() over (order by c.sort) - 1 as k from public.conn_options c) o\n"
        "     where r.route_id = p_route and r.week / 1000 = o.k;\n")
    # the connection step on a week's first slice, where the engine has it: after the day's fares, before the bookings
    rep("        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine\n"
        "        perform game.rm_attract();\n"
        "        perform game.rm_book();\n",
        "        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine\n"
        "        if d = 0 then   -- connections sell the whole week's travellers on its first day, as game.rm_sell\n"
        "          update pg_temp._r2 set s_cx = cx0 + g_cxb + g_cxl + g_cxu;\n"
        + cn2 + price +
        "        end if;\n"
        "        perform game.rm_attract();\n"
        "        if d = 0 then perform game.rm_connect(); end if;\n"
        "        perform game.rm_book();\n"
        "        if d = 0 then update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0; end if;\n")
    # the outcome: every route of the airline in the run, with its connecting travellers
    rep("      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp)\n",
        "      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp, cx)\n")
    rep("             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb)\n",
        "             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb),\n"
        "             coalesce(x.bk_cx, 0) + r.g_cxb + r.g_cxl + r.g_cxu\n")
    rep("       where r.airline_id = p_airline and r.week % 1000 = v_w and (p_route is null or r.route_id = p_route);\n",
        "       where r.airline_id = p_airline and r.week % 1000 = v_w;\n")
    cut("  select m.km into v_km from public.routes r join public.markets m", "  return v_res;\n",
        "  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;\n"
        "  -- the setting the route has now, where it is one of the named ones\n"
        "  select o.key into v_now from public.conn_options o join public.route_plans p on p.route_id = p_route\n"
        "   where o.network = p.network and (not o.network or (o.conn_pct = p.conn_pct and o.conn_share = p.conn_share)) order by o.sort limit 1;\n"
        "  return jsonb_build_object(\n"
        "    'weeks', jsonb_build_array(v_w0, v_w1), 'now', v_now,\n"
        "    'ask', (select round((2 * sum(p.seats) * v_km)::numeric) from pg_temp._po p where p.opt = 0 and p.route_id = p_route),\n"
        "    'options', (select jsonb_agg(jsonb_build_object('key', v_keys[q.opt + 1], 'route', round(q.route), 'others', round(q.others),\n"
        "                   'total', round(q.route) + round(q.others), 'connecting', round(q.cx), 'turned_away', round(q.spill)) order by q.opt)\n"
        "                  from (select p.opt, coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id = p_route))::numeric, 0) as route,\n"
        "                               coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id <> p_route))::numeric, 0) as others,\n"
        "                               coalesce((2 * sum(p.cx) filter (where p.route_id = p_route))::numeric, 0) as cx,\n"
        "                               coalesce((2 * sum(p.spill) filter (where p.route_id = p_route))::numeric, 0) as spill\n"
        "                          from pg_temp._po p group by p.opt) q));\n")
    assert 'p_weeks' not in src and 'p_pct' not in src and 'v_f ' not in src and 'v_f)' not in src, 'a use of the old arguments is left'
    return HEAD + '\n-- public.connection_quote, from public.lever_quote and the connection step of game.rm_sell as they stand\n' + src.rstrip() + ';\n' + TAIL
