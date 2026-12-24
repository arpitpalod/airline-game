import { readFile } from 'node:fs/promises';

let cached;
let cachedAt = 0;

export async function loadDataDictionary() {
  if (cached && Date.now() - cachedAt < 60_000) return cached;
  try {
    const raw = await readFile(new URL('../data/data-dictionary.json', import.meta.url), 'utf8');
    const parsed = JSON.parse(raw);
    cached = parsed && parsed.version === 1 && Array.isArray(parsed.tables) ? parsed : { version: 1, tables: [] };
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    cached = { version: 1, tables: [], status: 'not_generated' };
  }
  cachedAt = Date.now();
  return cached;
}

const termsFor = value => [...new Set(String(value || '').toLowerCase().match(/[a-z0-9_]+/g) || [])].filter(t => t.length > 2);
const hitScore = (value, terms) => {
  const hay = String(value || '').toLowerCase();
  return terms.reduce((n, term) => n + (hay.includes(term) ? hay.split(term).length - 1 : 0), 0);
};

export async function searchDataDictionary(query, { limit = 30, max_chars = 14000 } = {}) {
  const dictionary = await loadDataDictionary();
  const terms = termsFor(query);
  if (!terms.length) return { status: dictionary.status || 'available', tables: [], note: 'Provide business terms, table names or column names.' };
  const matches = [];
  for (const table of dictionary.tables) {
    const tableText = [table.schema, table.qualified_name, table.name, table.domain, table.description, table.purpose, ...(table.relationships || []).flatMap(x => [x.column, x.referenced_table, x.referenced_column, x.business_meaning]), ...(table.source_evidence || []).map(x => x.reference)].join(' ');
    const tableScore = hitScore(tableText, terms);
    const columns = (table.columns || []).map(column => {
      const score = hitScore([column.name, column.description, column.semantic_role, column.units, ...(column.source_evidence || []).map(x => x.reference)].join(' '), terms);
      return score ? { ...column, score } : null;
    }).filter(Boolean).sort((a,b) => b.score-a.score);
    if (tableScore || columns.length) matches.push({
      name: table.name, schema: table.schema || 'public', qualified_name: table.qualified_name || ('public.' + table.name), domain: table.domain, description: table.description, purpose: table.purpose,
      confidence: table.confidence, status: table.status, source_evidence: table.source_evidence || [], relationships: table.relationships || [],
      columns: columns.slice(0, 40), score: tableScore + columns.reduce((n,c)=>n+c.score,0)
    });
  }
  const ranked = matches.sort((a,b)=>b.score-a.score).slice(0, Math.max(1, Math.min(100, limit)));
  const budget = Math.max(2000, Math.min(40000, Number(max_chars) || 14000));
  const selected = [];
  let used = 0;
  for (const match of ranked) {
    const size = JSON.stringify(match).length;
    if (used + size <= budget) { selected.push(match); used += size; continue; }
    if (!selected.length) {
      const compact = { ...match, columns: (match.columns || []).slice(0, 8), truncated_columns: Math.max(0, (match.columns || []).length - 8) };
      selected.push(compact); used += JSON.stringify(compact).length;
    }
    break;
  }
  return {
    status: dictionary.status || 'available',
    generated_at: dictionary.generated_at || null,
    total_tables: dictionary.tables.length,
    matches: selected,
    omitted_matches: Math.max(0, ranked.length - selected.length),
    context_chars: used,
    context_char_budget: budget
  };
}

export async function inspectDataDictionary(tableName) {
  const dictionary = await loadDataDictionary();
  const requested = String(tableName || '');
  const table = dictionary.tables.find(item => (item.qualified_name || ((item.schema || 'public') + '.' + item.name)) === requested)
    || (!requested.includes('.') ? dictionary.tables.find(item => item.name === requested && (item.schema || 'public') === 'public') : null);
  if (!table) return { found: false, table: tableName, note: 'No business dictionary entry exists yet. Use live schema inspection; do not infer a definition.' };
  return { found: true, generated_at: dictionary.generated_at || null, ...table };
}
