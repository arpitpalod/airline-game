// What the model is shown about one table. In order: the SQL that creates and changes it (with the comments written
// beside the columns), then for every column a few lines of code that write or read it. One shared cap used to be
// filled by whichever files sorted first, so most columns reached the model with nothing about them.
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

let files;
function load() {
  files ||= execFileSync('git', ['ls-files', 'supabase', 'app/src', 'docs', 'CLAUDE.md'], { encoding: 'utf8' })
    .split('\n').filter(f => /\.(sql|ts|tsx|md|py)$/.test(f) && !f.startsWith('supabase/seed'))
    .sort((a, b) => rank(a) - rank(b) || a.localeCompare(b))
    .map(path => ({ path, lines: readFileSync(path, 'utf8').split('\n') }));
  return files;
}
const rank = f => f.startsWith('supabase/migrations') ? 0 : f.startsWith('supabase') ? 1 : f.startsWith('app') ? 2 : 3;
const word = w => new RegExp(`(?<![A-Za-z0-9_])${w.replace(/[^A-Za-z0-9_]/g, '')}(?![A-Za-z0-9_])`, 'i');

export function sourceEvidence(schema, table, columns, max = 45000) {
  const out = new Map();
  let size = 0;
  const add = (f, i) => {
    const key = f.path + ':' + (i + 1), text = f.lines[i].trim();
    if (!text || out.has(key) || size > max) return false;
    const at = f.path.endsWith('.md') ? Math.max(0, text.search(word(table)) - 100) : 0;
    const line = `${key}:${text.slice(at, at + 300)}`;
    out.set(key, line); size += line.length + 1; return true;
  };
  const name = `(?:${schema}\\.)${schema === 'public' ? '?' : ''}"?${table}"?(?![A-Za-z0-9_])`;
  const starts = new RegExp(`^\\s*(create\\s+(or\\s+replace\\s+)?(materialized\\s+)?(table|view)(\\s+if\\s+not\\s+exists)?|alter\\s+table(\\s+only)?|comment\\s+on\\s+(table|column))\\s+${name}`, 'i');
  const touches = word(table), mine = [];
  for (const f of load()) {
    if (!f.lines.some(l => touches.test(l))) continue;
    mine.push(f);
    if (!f.path.endsWith('.sql')) continue;
    f.lines.forEach((l, i) => {
      if (!starts.test(l)) return;
      let from = i; while (from > 0 && /^\s*--/.test(f.lines[from - 1])) from--;
      for (let j = from; j < f.lines.length && j < i + 60; j++) { add(f, j); if (j >= i && /;\s*(--.*)?$/.test(f.lines[j])) break; }
    });
  }
  for (const column of columns) {
    const has = word(column);
    let found = 0;
    // first where the table is named within a few lines of the column, then anywhere in a file about the table
    for (const near of [8, 60]) for (const f of mine) {
      for (let i = 0; i < f.lines.length && found < 3; i++) {
        if (has.test(f.lines[i]) && f.lines.slice(Math.max(0, i - near), i + near + 1).some(l => touches.test(l)) && add(f, i)) found++;
      }
    }
  }
  return [...out.values()].join('\n');
}
