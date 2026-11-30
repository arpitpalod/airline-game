# Migration 0042: the old computer-run airline planner goes (refactor, part 1). Built with tools/fnpatch.py.
HEAD = """-- Migration 0042 (spec 14.34): refactor groundwork. No rule changes for any world.
--
-- What changes:
--  * The old computer-run airline planner (before 0024: one route per aircraft) is gone. Its four functions
--    game.bot_seed_v1, bot_enter_v1, bot_exit_v1 and bot_quarter_v1 were kept only for the older local checks, which now
--    run with the current planner; game.bot_seed, bot_enter, bot_exit and bot_quarter lose the switch to them, and the
--    game value bot_plan (1 everywhere live) is deleted.
--  * Built with tools/fnpatch.py from the current definitions (tools/patches/0042_refactor_groundwork.py).
"""
PATCHES = [
    ('game.bot_seed', [("  if game.param('bot_plan') = 0 then return game.bot_seed_v1(p_world); end if;\n", '')]),
    ('game.bot_enter', [("  if game.param('bot_plan') = 0 then return game.bot_enter_v1(p_world, p_day); end if;\n", '')]),
    ('game.bot_exit', [("  if game.param('bot_plan') = 0 then return game.bot_exit_v1(p_world, p_day); end if;\n", '')]),
    ('game.bot_quarter', [("  if game.param('bot_plan') = 0 then return game.bot_quarter_v1(p_world, p_day); end if;\n", '')]),
]
TAIL = """
drop function game.bot_seed_v1(uuid);
drop function game.bot_enter_v1(uuid, integer);
drop function game.bot_exit_v1(uuid, integer);
drop function game.bot_quarter_v1(uuid, integer);
delete from public.game_params where key = 'bot_plan';
"""
