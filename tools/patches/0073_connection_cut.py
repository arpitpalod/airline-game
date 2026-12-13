"""Migration 0073: a connection's cut is worked out on the go (spec 14.61).

Run: python3 -I tools/fnpatch.py tools/patches/0073_connection_cut.py supabase/migrations/0073_connection_cut.sql
(delete the migration file first when rebuilding: it is applied to the local database the definitions come from).

The old texts are cut out of the migrations that last defined them (0071 for the connection step, 0072 for the data
bank), so no long line is typed twice; fnpatch still refuses an edit whose old text is not there exactly once.
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
M71 = open(os.path.join(ROOT, 'supabase', 'migrations', '0071_connection_fare.sql')).read()
M72 = open(os.path.join(ROOT, 'supabase', 'migrations', '0072_connections_data_bank.sql')).read()


def cut(text, start, end):
    a = text.index(start)
    return text[a:text.index(end, a) + len(end)]


HEAD = """-- Migration 0073 (spec 14.61; the owner, 13 Dec 2026, 01:33 IST): A CONNECTION'S CUT IS WORKED OUT ON THE GO.
--
-- His words: "can we not fixate this at 10, 20, 30 and make it variable calculated on the go. Let's also keep it
-- anything between 0 and 50%"; "can we atleast make it weighted average by distance"; "Until 50% cheaper on one market
-- in connection is fine as long as it's not selling"; the way round "as global setting that can be changed. Keep it
-- 1.7 by default".
--
-- ONE RULE CHANGES (the fingerprint is new and recorded). Since 0071 a connection sold at the average of its two
-- routes' settings (90, 80 or 70%) of the city pair's own fare, shared between the routes by their own fares. Now:
--   * the city pair's own fare (0071: its cheapest nonstop on sale with seats left, or its reference fare at the
--     world's fare level) is split between the connection's two flights BY DISTANCE;
--   * each flight takes its own cut off its part: conn_cut_rate (G, 1) times the share of its seats autopilot expects
--     to fly empty at its lowest sensible fare (seats left less the travellers it still expects, over its seats), at
--     most conn_cut_max (G, 0.5). A flight expected to fill gives nothing off; one expected to fly 30% empty gives 30%
--     off its part; one expected to fly half empty or worse gives half off;
--   * so the ticket's cut is the average of the two flights' cuts weighted by distance, and it is worked out again
--     every week of selling from what autopilot then believes;
--   * as before, a flight takes the traveller only while its part covers its bid price and its seats for connecting
--     travellers last.
-- route_plans.conn_pct is no longer read by this engine (the first engine, which only the older checks run, still
-- reads it); a route's setting (public.conn_options) now says only how many of its seats connecting travellers may
-- take. The way round stays conn_calc_detour (1.7 since 0071): the Admin screen gets a Connections card for it and for
-- the two new values. Nothing is hard coded: both sizes are game values.
--
-- Also: game.action_text keeps a number's decimals in a register text ({n:key} wrote 1.7 as 2; every value named so
-- far was whole). And game.truth_connections (the data bank) gives the new rule and, for each airport a pair could go through, the
-- fare with no cut and with the deepest, and the share of the pair's travellers each would win.

insert into public.game_params (key, num, note) values
  ('conn_cut_max', 0.5, 'the deepest cut a flight gives connecting travellers on its part of the city pair''s fare (0073)'),
  ('conn_cut_rate', 1, 'a flight''s cut for connecting travellers per share of its seats autopilot expects to fly empty: at 1, a flight expected to fly 30% empty gives 30% off its part (0073)');
update public.game_params set note = note || '; not read by the second engine since 0073 (a connection''s price is worked out on the go)' where key in ('conn_pct_min', 'conn_pct_max');

update public.conn_options set line = 'Connecting travellers may take 1 seat in 10' where key = 'locals';
update public.conn_options set line = 'Connecting travellers may take 3 seats in 10' where key = 'balanced';
update public.conn_options set line = 'Connecting travellers may take 6 seats in 10' where key = 'feed';
"""

# ---------- the connection step: game.rm_sell and its copy in public.connection_quote ----------
OLD_PRICE = cut(M71, "  -- the connection sells at the two routes' settings of that fare, shared between them by their own fares\n",
                "   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;\n")
NEW_PRICE = """  -- 0073: the pair's fare is split between the two flights by distance, and each takes its own cut off its part: the
  -- share of its seats autopilot expects to fly empty at its lowest sensible fare (conn_cut_rate of it, at most conn_cut_max)
  drop table if exists pg_temp._ccut;
  create temp table _ccut on commit drop as
  select r.route_id, r.week, r.km, r.bpe, r.cap_e, r.s_e, r.s_cx, r.cshare,
         least(v_cmax, v_crate * greatest(0, r.re - coalesce(z.ce, 0)) / greatest(r.cap_e, 1)) as cut
    from pg_temp._r2 r
    left join (select route_id, week, sum(ce) as ce from pg_temp._b2 group by route_id, week) z on z.route_id = r.route_id and z.week = r.week
   where r.nw;
  create index on pg_temp._ccut (route_id, week);
  update pg_temp._cn2 c set p1 = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut), p2 = c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut),
         open_ = c.pfare * r1.km / (r1.km + r2.km) * (1 - r1.cut) >= r1.bpe and c.pfare * r2.km / (r1.km + r2.km) * (1 - r2.cut) >= r2.bpe
           and least(r1.cap_e - r1.s_e, r1.cshare * r1.cap_e - r1.s_cx) > 0.5
           and least(r2.cap_e - r2.s_e, r2.cshare * r2.cap_e - r2.s_cx) > 0.5
    from pg_temp._ccut r1, pg_temp._ccut r2
   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;
"""
DECL = "  v_cmax float8 := greatest(0, least(1, game.param('conn_cut_max')))::float8;\n  v_crate float8 := greatest(0, game.param('conn_cut_rate'))::float8;\n"
SELL_DECL = "  v_region text := game.world_region(p_world);\n"
QUOTE_DECL = "  v_c int; v_km float8; v_now text; v_keys text[]; v_me text;\n"

# ---------- the data bank ----------
T_DECL = "v_ns float8; v_pf float8; v_now int; v_ratio float8;\n"
T_RATIO = cut(M72, "  v_ratio := 0.8 * v_pf / m.ref_fare;", "\n")
T_RULE = "      'fare_share_from', (v->>'conn_pct_min')::float8, 'fare_share_to', (v->>'conn_pct_max')::float8,\n"
T_NOTE = cut(M72, "    -- every airport the pair could be joined through, busiest airport first: what a connection at Balanced would cost\n",
             "as the only way to fly\n")
T_FARE = "'fare', round(0.8 * v_pf),\n"
T_WINS = cut(M72, "                'wins_pct', round((100 * (m.n_biz * q.sb + m.n_lei * q.sl + m.n_bud * q.su)", "::numeric, 1))\n")
T_SU = "                     power(z.xu, v_lam) / (1 + power(z.xu, v_lam)) as su\n"
T_X = cut(M72, "                             game.sell_x((v->>'seg_biz_a')::float8", " as xu\n")   # the three lines xb, xl, xu
assert T_X.count('\n') == 3 and T_X.count('v_ratio') == 3
T_X2 = T_X.replace('v_ratio', 'v_ratio2').replace(' as xb,', ' as xb2,').replace(' as xl,', ' as xl2,').replace(' as xu\n', ' as xu2\n')

PATCHES = [
    ('game.rm_sell', [(SELL_DECL, SELL_DECL + DECL), (OLD_PRICE, NEW_PRICE)]),
    ('public.connection_quote', [(QUOTE_DECL, QUOTE_DECL + DECL), (OLD_PRICE, NEW_PRICE)]),
    ('game.truth_connections', [
        (T_DECL, "v_ns float8; v_pf float8; v_now int; v_ratio float8; v_ratio2 float8; v_cmax float8;\n"),
        (T_RATIO, "  v_cmax := greatest(0, least(1, (v->>'conn_cut_max')::float8));\n"
                  "  v_ratio := v_pf / m.ref_fare;   -- 0073: with no cut, against the reference fare travellers judge by\n"
                  "  v_ratio2 := (1 - v_cmax) * v_pf / m.ref_fare;   -- and with the deepest cut on both flights\n"),
        (T_RULE, "      'cut_at_most', v_cmax, 'cut_per_empty_share', (v->>'conn_cut_rate')::float8,\n"),
        (T_NOTE, "    -- every airport the pair could be joined through, busiest airport first: what a connection would cost there with\n"
                 "    -- no cut and with the deepest (0073), and the share of the pair's travellers each would win as the only way to fly\n"),
        (T_FARE, "'fare', round(v_pf), 'fare_deepest', round((1 - v_cmax) * v_pf),\n"),
        (T_WINS, T_WINS[:-2] + ",\n                'wins_pct_deepest', round((100 * (m.n_biz * q.sb2 + m.n_lei * q.sl2 + m.n_bud * q.su2) / nullif(m.n_biz + m.n_lei + m.n_bud, 0))::numeric, 1))\n"),
        (T_SU, T_SU[:-1] + ",\n                     power(z.xb2, v_lam) / (1 + power(z.xb2, v_lam)) as sb2, power(z.xl2, v_lam) / (1 + power(z.xl2, v_lam)) as sl2,\n"
                           "                     power(z.xu2, v_lam) / (1 + power(z.xu2, v_lam)) as su2\n"),
        (T_X, T_X[:-1] + ",\n" + T_X2),
    ]),
    # a register text's {n:key} wrote a number without its decimals (1.7 came out as 2): keep up to two
    ('game.action_text', [("else trim(to_char(v, 'FM999999990.##'), '.') end);",
                           "else rtrim(rtrim(to_char(v, 'FM999999990.00'), '0'), '.') end);   -- 0073: decimals kept (1.7 was written as 2)")]),
]

TAIL = """
-- ---------- the register and the playbook ----------
update public.player_actions
   set does = 'Lets travellers who change planes at a base use this route as one flight of their journey. on: sell them or not. conn_share: the share of the route''s seats they may take (0 to 1; the card offers 0.1, 0.3 and 0.6). Their price is never set by hand: autopilot splits what flying the city pair direct costs between the two flights by distance, and each flight takes its own cut off its part, the share of its seats it expects to fly empty, at most {pct:conn_cut_max}. A flight takes a connecting traveller only while its part covers what the seat is worth. A connection may be at most {n:conn_calc_detour} times as long as flying direct. More travellers on thin routes and fuller aircraft, against local travellers turned away on full ones; a late first flight makes them miss the second (compensation, brand). The app offers four settings and shows what each would bring before one is saved: Nonstop only (on false); Locals first (conn_share 0.1); Balanced (0.3); Feed the network (0.6). Recommend one of the four.',
       fields = (select jsonb_agg(f order by o) from jsonb_array_elements(fields) with ordinality x(f, o) where f->>'name' <> 'conn_pct')
 where fn = 'set_network';

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, left(p.body, strpos(p.body, E'\\n\\n## 16. ') - 1)
  || E'\\n\\n## 16. What a connection costs (this replaces what sections 14 and 15 say about its price)\\n\\n'
  || 'A connection''s price is worked out by autopilot every week, never set by hand. What flying the city pair direct costs (its cheapest nonstop, or its reference fare where nobody flies it) is split between the two flights by distance. Each flight then takes its own cut off its part: the share of its seats autopilot expects to fly empty, up to a limit (the limit and the longest way round are given with set_network in the look-up actions). A flight takes the traveller only while its part covers what its seat is worth. So a flight that fills by itself gives no cut and takes few connecting travellers, and a flight that would leave half empty gives its part at half price. The route''s setting (set_network) now says only how many of its seats connecting travellers may take: none, 1, 3 or 6 in 10. Evidence before advising a setting: the route''s load and travellers turned away (look-ups routes and selling) and its connecting travellers (look-up chair). More seats for them where seats fly empty; fewer where local travellers are turned away. You cannot run the card''s quote (See what each brings): tell the player to press it before choosing, and tag advice given without it Likely at most.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""
