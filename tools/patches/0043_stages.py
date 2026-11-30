# Migration 0043: selling and the day's money split into stages, the text of each moved unchanged (refactor, part 2).
import re

NEEDS = ['game.sell_week', 'game.day_ops']

HEAD = """-- Migration 0043 (spec 14.34): selling and the day's money split into stages. No rule changes: every statement runs as
-- before, in the same order; only where it is written changes (built by tools/fnpatch.py, tools/patches/0043_stages.py).
--
--  * game.sell_week (639 lines) keeps its start (game values, gems, computer-run networks, booking curves) and calls eight
--    stages: game.sell_refunds, sell_seats, sell_fares, sell_demand, sell_book, sell_fly, sell_watch, sell_insights.
--  * game.day_ops (558 lines) keeps its start (game values, the day's tables) and calls four: game.day_capacity,
--    day_demand, day_costs, day_results.
--  * The stages share the parent's tables (pg_temp) and read its game values from pg_temp._g (selling) and pg_temp._gd
--    (the day), so the hand-kept list of game values stays in one place for each.
"""


def split(defn, marks):
    """The function's header (up to AS $function$), its declare block, its body cut at each marker, and the end."""
    i = defn.index('AS $function$\n') + len('AS $function$\n')
    head, rest = defn[:i], defn[i:]
    j = rest.index('\nbegin\n')
    decl, body = rest[:j + 1], rest[j + len('\nbegin\n'):]
    assert body.rstrip().endswith('end $function$'), body[-60:]
    body = body.rstrip()[:-len('end $function$')]
    cuts = [body.index(m) for m in marks]
    assert cuts == sorted(cuts), marks
    parts = [body[:cuts[0]]] + [body[a:b] for a, b in zip(cuts, cuts[1:] + [len(body)])]
    return head, decl, parts


def stage(head, name, title, decl, start, text):
    h = re.sub(r'FUNCTION game\.\w+\(', f'FUNCTION game.{name}(', head, count=1)
    return f"\n{h}-- {title} (0043: moved here unchanged; called in order by its parent)\n{decl}begin\n{start}{text}end $function$;\n"


def BUILD(defs):
    out = [HEAD]
    # ---- selling
    sw = defs['game.sell_week']
    assert 'update public.worlds' not in sw   # the stages read the world row again: nothing in selling may change it
    sm = ['  -- 1. Routes closed:', '  -- 2. Seats on sale:', '  -- 3. Fares.', "  -- 4. This week's bookings.",
          "  -- 0039: seats. Each route's seats go to", '  -- 5. The flight week now starting closes.', '  -- 6. What rivals can see:',
          '  -- What works where (0020):']
    names = [('sell_refunds', 'Selling, stage 1 of 8: routes closed, tickets refunded'),
             ('sell_seats', 'Selling, stage 2 of 8: seats on sale'),
             ('sell_fares', 'Selling, stage 3 of 8: fares'),
             ('sell_demand', "Selling, stage 4 of 8: this week's travellers and their choices (nonstops, connections, airlines outside the world, events, gems)"),
             ('sell_book', 'Selling, stage 5 of 8: seats and bookings'),
             ('sell_fly', 'Selling, stage 6 of 8: the flight week now starting closes'),
             ('sell_watch', 'Selling, stage 7 of 8: what rivals can see'),
             ('sell_insights', 'Selling, stage 8 of 8: what works where')]
    head, decl, parts = split(sw, sm)
    top = parts[0]
    m = re.search(r"  select \* into g from jsonb_to_record\(game\.params_for\(p_world\)\) as x\((.*?)\);([^\n]*)\n", top, re.S)
    assert m and top.count('select * into g from') == 1
    top = top.replace(m.group(0), "  drop table if exists pg_temp._g;   -- 0043: the stages read the game values from here\n"
                      f"  create temp table _g on commit drop as select * from jsonb_to_record(game.params_for(p_world)) as x({m.group(1)});{m.group(2)}\n"
                      "  select * into g from pg_temp._g;\n")
    start = "  select * into rw from public.worlds where id = p_world;\n  select * into g from pg_temp._g;\n"
    out.append(f"\n{head}{decl}begin\n{top}" + ''.join(f"  perform game.{n}(p_world, p_day);\n" for n, _ in names) + "end $function$;\n")
    for (n, t), text in zip(names, parts[1:]):
        out.append(stage(head, n, t, decl, start, text))

    # ---- the day's money
    do = defs['game.day_ops']
    assert 'update public.worlds' not in do
    dm = ['  -- Step 3: capacity from the rotations', '  -- Step 4: demand.', '  -- Step 5: costs per flight.', '  -- Step 6: results']
    head, decl, parts = split(do, dm)
    top = parts[0]
    seas = re.search(r"\n  select biz, lei, bud into v_sb, v_sl, v_su from public\.season_factors\n[^\n]*\n  v_grow := [^\n]*\n", top)
    assert seas
    top = top.replace(seas.group(0), '\n')
    m = re.search(r"  select \* into g from jsonb_to_record\(game\.params_for\(p_world\)\) as x\((.*?)\);([^\n]*)\n", top, re.S)
    assert m
    top = top.replace(m.group(0), "  drop table if exists pg_temp._gd;   -- 0043: the stages read the game values from here\n"
                      f"  create temp table _gd on commit drop as select * from jsonb_to_record(game.params_for(p_world)) as x({m.group(1)});{m.group(2)}\n"
                      "  select * into g from pg_temp._gd;\n")
    dnames = [('day_capacity', "The day, stage 1 of 4: capacity from the rotations of aircraft in service, and crews"),
              ('day_demand', "The day, stage 2 of 4: demand, and each airline's passengers"),
              ('day_costs', 'The day, stage 3 of 4: costs per flight'),
              ('day_results', "The day, stage 4 of 4: results")]
    for (n, t), text in zip(dnames, parts[1:]):
        for v in ['v_sb', 'v_sl', 'v_su', 'v_grow']:
            if n != 'day_demand':
                assert not re.search(rf'\b{v}\b', text), (n, v)
    dstart = "  select * into rw from public.worlds where id = p_world;\n  select * into g from pg_temp._gd;\n"
    out.append(f"\n{head}{decl}begin\n{top}" + ''.join(f"  perform game.{n}(p_world, p_day);\n" for n, _ in dnames) + "end $function$;\n")
    for (n, t), text in zip(dnames, parts[1:]):
        extra = seas.group(0).lstrip('\n') if n == 'day_demand' else ''
        out.append(stage(head, n, t, decl, dstart + extra, text))
    return ''.join(out)
