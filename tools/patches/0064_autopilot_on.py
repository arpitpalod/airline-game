# Migration 0064: autopilot's learning switched on (the three values), and the three things that had to change with it.
HEAD = r"""-- 0064: autopilot's learning is switched on (spec 14.52; the owner, 11 Dec 2026: "switch on the autopilot learning
-- please [...] do whatever needs to be done for it").
--
-- 1. THE SWITCH. autopilot_skill 0.84, bot_skill 0.87, ps_market_sd 0.5: the sizes 0057 was measured with. From the next
--    week of selling in every world, autopilot prices from what it has learned of a market, not from the market's own
--    figures: its forecast of travellers starts from a rough guess (or the airline's study, 0059) and every flown week
--    counts for more; its figure for how much a city pair's travellers mind the price starts at the region's; near
--    departure it sees rivals' fares a week late. The computer-run airlines the same, a little ahead. Each city pair
--    now has a price sensitivity of its own. A game admin can still set the skill on the Admin screen (1 = off).
--    Every airline earns less than with an autopilot that knew everything (measured for 0057: players' ticket money
--    about 12% lower). The 200-day fingerprint changes and is recorded again.
--
-- 2. WHAT A QUOTE SELLS TO (public.lever_quote, public.rm_preview). Both sold the weeks ahead to the market's own
--    expected travellers. With learning on, that would have told a player the truth about the market: move the
--    forecast until "as expected" earns most, and the forecast is right. They now sell to the travellers the airline's
--    own autopilot expects, who mind the price as it believes (game.rm_believe): a quote is what the airline's RM team
--    expects, never what the market holds. With learning off the two are the same, and nothing changes.
--
-- 3. PRICE RESEARCH STARTS BY ITSELF, ON EVERY ROUTE, FOR EVERY AIRLINE (ptest_auto 1). The owner dropped the price test's
--    button (9 Dec: no real opposite) and ruled that autopilot is not short of hands (11 Dec: "it can do as much
--    research as required, the pace can be slow but one market cant wait for the other market to finish"). So the
--    engine starts 0063's test on each route as soon as it has ptest_min_flown (4) flown flight weeks, for players on
--    autopilot's fares and for computer-run airlines alike, every route at once; a signed-in player can no longer start
--    one. The test itself is 0063's, unchanged: four weeks of fares 8% above and below, then the city pair is known to
--    within about 10%. (With ptest_auto 0 it is 0063 as built: a player starts it, a computer-run airline one at a time
--    where it pays; the checks written for 0063 run that way.)
--
-- Known, and not changed here: a tested city pair stays known for the season, which the owner's rule that autopilot
-- never finishes learning (principle 12) will change when markets move; a quote still plays the rivals forward with
-- their own plans and beliefs.

update public.game_params set num = 0.84 where key = 'autopilot_skill';
update public.game_params set num = 0.87 where key = 'bot_skill';
update public.game_params set num = 0.5 where key = 'ps_market_sd';
insert into public.game_params (key, num, note) values
('ptest_auto', 1, 'price research: 1 = autopilot starts it by itself on every route with ptest_min_flown flown weeks, for every airline, and players cannot start one (0064); 0 = as 0063: a player starts it, computer-run airlines by bot_ptest_payback');

-- A quote's world is the asking airline's belief: on each of its markets and flight weeks in pg_temp._r2 / _m2, the
-- travellers still to come are the ones its autopilot expects (the market's expected travellers times its own forecast
-- multiple) and they mind the price as it believes. Every airline's forecast multiple is scaled back by the same factor,
-- so each still forecasts what it forecast (the asking airline's becomes 1: in its own picture it is right).
create or replace function game.rm_believe(p_airline uuid) returns void
language plpgsql set search_path to '' as $$
begin
  drop table if exists pg_temp._bl;
  create temp table _bl on commit drop as
  select r.a, r.b, r.week, greatest(1e-6, avg(r.fcm)) as fcm, avg(r.psb) as psb
    from pg_temp._r2 r where r.airline_id = p_airline group by r.a, r.b, r.week;
  update pg_temp._m2 q set tb = q.tb * f.fcm, tl = q.tl * f.fcm, tu = q.tu * f.fcm, psx = f.psb
    from pg_temp._bl f where f.a = q.a and f.b = q.b and f.week = q.week;
  update pg_temp._r2 r set fcm = r.fcm / f.fcm, psx = f.psb
    from pg_temp._bl f where f.a = r.a and f.b = r.b and f.week = r.week;
end $$;
"""

SCOPE = """    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
"""
BELIEVE = SCOPE + """    -- 0064: sold to the travellers the airline's own autopilot expects, who mind the price as it believes
    perform game.rm_believe(p_airline);
"""

PATCHES = [
    ('public.lever_quote', [(SCOPE, BELIEVE)]),
    ('public.rm_preview', [(SCOPE, BELIEVE)]),
    ('game.ptest_week', [
        ("""declare v_w int := game.week_of(p_day); j jsonb; v_zb float8; v_pay float8; r record;
begin""",
         """declare v_w int := game.week_of(p_day); j jsonb; v_zb float8; v_pay float8; r record;
  v_auto boolean := coalesce(game.param('ptest_auto'), 0) > 0;   -- 0064
begin"""),
        ("""  v_pay := coalesce(game.param('bot_ptest_payback'), 0)::float8;
""",
         """  -- 0064: autopilot starts its own price research on every route that can have it, for every airline, all at once
  -- (ptest_routes gives 'open' only where learning is on, fares are autopilot's and the route has flown long enough)
  if v_auto then
    for r in
      select al.id as airline_id, q.route_id
        from public.airlines al
        cross join lateral game.ptest_routes(al.id) q
       where al.world_id = p_world and al.status = 'active' and q.state = 'open'
       order by al.id, q.route_id
    loop
      begin
        perform public.start_price_test(r.airline_id, r.route_id);
      exception when others then   -- research that cannot start must never stop the world's day (as 0044)
        raise warning 'price research not started for airline % on route %: %', r.airline_id, r.route_id, sqlerrm;
      end;
    end loop;
    return;
  end if;
  v_pay := coalesce(game.param('bot_ptest_payback'), 0)::float8;
"""),
    ]),
    ('public.start_price_test', [
        ("""  rw := game.actor(p_airline, false);
""",
         """  rw := game.actor(p_airline, false);
  -- 0064: autopilot starts its own research; the engine calls this for every airline, a signed-in player cannot
  if coalesce(game.param('ptest_auto'), 0) > 0 and not game.is_server() then
    raise exception 'Autopilot starts its price research by itself'; end if;
"""),
    ]),
]

TAIL = r"""
revoke all on function game.rm_believe(uuid) from public, anon, authenticated;
"""
