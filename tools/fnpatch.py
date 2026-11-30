"""Write a migration that redefines functions from their current definitions, with checked edits.

Usage: python3 -I tools/fnpatch.py patch.py supabase/migrations/00NN_name.sql

patch.py defines:
  HEAD = '-- Migration 00NN (spec ...): ...\\n...'   # the migration's opening comment and any plain SQL (tables, values)
  PATCHES = [('game.sell_week', [(old, new), ...]), ...]   # each old text must occur exactly once
  TAIL = '...'                                        # optional SQL after the functions
or, for a restructure (splitting or moving code):
  NEEDS = ['game.sell_week', ...]                     # the functions whose current definitions it needs
  BUILD = lambda defs: '...'                          # returns the whole migration text

The current definitions come from the local test database with every migration in supabase/migrations applied
(tools/pgtest/fndef.mjs), so a patch always starts from what is live once those migrations are. A function patched
with no edits is written unchanged (useful to move code without changing it).
"""
import json, os, runpy, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def current(names):
    out = subprocess.run(['node', 'fndef.mjs', '../../supabase/migrations', *names], cwd=os.path.join(ROOT, 'tools', 'pgtest'),
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def edit(name, text, edits):
    for i, (old, new) in enumerate(edits):
        n = text.count(old)
        if n != 1:
            sys.exit(f'{name}, edit {i + 1}: the old text occurs {n} times, not once:\n{old[:200]}')
        text = text.replace(old, new)
    return text


def main():
    spec, out = sys.argv[1], sys.argv[2]
    p = runpy.run_path(spec)
    if 'BUILD' in p:   # a restructure: BUILD(current definitions) returns the whole migration
        with open(out, 'w') as f:
            f.write(p['BUILD'](current(p['NEEDS'])))
        print(f'wrote {out} from {len(p["NEEDS"])} functions')
        return
    defs = current([n for n, _ in p['PATCHES']])
    parts = [p.get('HEAD', '')]
    for name, edits in p['PATCHES']:
        parts.append(f'\n-- {name}\n' + edit(name, defs[name], edits).rstrip() + ';\n')
    parts.append(p.get('TAIL', ''))
    with open(out, 'w') as f:
        f.write(''.join(parts))
    print(f'wrote {out}: {len(p["PATCHES"])} functions')


if __name__ == '__main__':
    main()
