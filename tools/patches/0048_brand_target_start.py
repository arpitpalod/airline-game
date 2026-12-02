# Migration 0048: the smoothed brand target starts at the airline's brand. Built with tools/fnpatch.py.
HEAD = """-- Migration 0048: the smoothed brand target starts at the airline's brand, not at one day's target (spec 14.38).
--
-- 0047 started an airline's smoothed target (airlines.brand_target) at its first day's target. On a day with a grounding a
-- small airline's day target can be far below zero (300 points per unit share of flights cancelled), and brand then fell
-- at 4% a day for about two weeks for no lasting reason (seen in a rolled-back live day in Test World, 2 Dec 2026). Now the
-- target starts at the brand and moves a tenth of the way to each day's target, from the first day. Every airline's
-- target is set back to its brand once, so the first days under 0047 leave nothing behind.
update public.airlines set brand_target = brand;
"""
PATCHES = [
    ('game.day_results', [
        ("""     set brand_target = coalesce(al.brand_target, al.brand_day) + v_tsm * (al.brand_day - coalesce(al.brand_target, al.brand_day))""",
         """     set brand_target = coalesce(al.brand_target, al.brand) + v_tsm * (al.brand_day - coalesce(al.brand_target, al.brand))   -- 0048: starts at the brand"""),
    ]),
]
TAIL = ""
