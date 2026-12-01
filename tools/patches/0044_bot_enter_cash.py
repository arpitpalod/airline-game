# Migration 0044: computer-run airlines without the cash to launch a route don't try to. Built with tools/fnpatch.py.
HEAD = """-- Migration 0044: a computer-run airline short of cash no longer stops its world's day.
--
-- What was wrong: at a quarter end, game.bot_enter opens routes to contest players (open_route, which books the launch
-- fee). A computer-run airline whose cash had gone below zero was refused the fee ("Not enough cash"), the error ran up
-- through bot_quarter into game.run_day, and the whole day failed. Live, game.tick would retry that day every minute and
-- the world would stop. Found by the season simulation (1 Dec 2026): both runs stopped near day 455 when Koel Air, in the
-- red, tried to enter a player's market. No running world is at risk today (every computer-run airline in Test World has
-- cash), but a full World 1 could reach it in its second year.
--
-- What changes: game.bot_enter opens no new market for an airline whose cash is below bot_enter_min_cash (G, Rs 20 crore,
-- the same floor as the yearly hub study): an airline in the red doesn't expand. Nothing else changes.
insert into public.game_params (key, num, note) values
  ('bot_enter_min_cash', 200000000, 'a computer-run airline enters a player''s market only with at least this much cash (0044)');
"""
PATCHES = [
    ('game.bot_enter', [(
        "      v_route := public.open_route(al.id, cand.base, cand.other, v_fare);\n",
        "      -- 0044: no new market without the cash to launch it; the launch fee would be refused and stop the day\n"
        "      exit when (select f.cash_inr from public.airline_finance f where f.airline_id = al.id) < game.param('bot_enter_min_cash');\n"
        "      v_route := public.open_route(al.id, cand.base, cand.other, v_fare);\n")]),
]
TAIL = ""
