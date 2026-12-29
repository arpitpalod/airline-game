import { gh } from './core.js';
import { searchDatabaseCatalogue } from './database.js';

let treeCache;
let treeCacheRef;
let treeCachedAt = 0;
const sourceRef = () => process.env.VERCEL_GIT_COMMIT_REF || 'main';
const fileCache = new Map();
const TREE_TTL = 5 * 60_000;
const FILE_TTL = 5 * 60_000;

const stop = new Set(['about','after','again','also','and','are','can','does','from','game','how','into','its','more','that','the','their','them','then','this','what','when','where','which','with','would']);
const tokens = value => String(value || '').toLowerCase().match(/[a-z0-9_]+/g)?.filter(t => t.length > 2 && !stop.has(t)) || [];
const score = (value, terms) => {
  const hay = String(value || '').toLowerCase();
  return terms.reduce((n, term) => n + (hay.includes(term) ? (hay.split(term).length - 1) : 0), 0);
};

async function tree() {
  const ref = sourceRef();
  if (treeCache && treeCacheRef === ref && Date.now() - treeCachedAt < TREE_TTL) return treeCache;
  const result = await gh('/git/trees/' + encodeURIComponent(ref) + '?recursive=1');
  if (result.truncated) throw new Error('GitHub returned a truncated repository tree; refusing to build an incomplete project map.');
  treeCache = (result.tree || []).filter(item => item.type === 'blob').map(item => item.path);
  treeCacheRef = ref;
  treeCachedAt = Date.now();
  return treeCache;
}

async function readRepoFile(path) {
  const ref = sourceRef();
  const cacheKey = ref + ':' + path;
  const cached = fileCache.get(cacheKey);
  if (cached && Date.now() - cached.at < FILE_TTL) return cached.content;
  const result = await gh('/contents/' + path.split('/').map(encodeURIComponent).join('/') + '?ref=' + encodeURIComponent(ref));
  const raw = result.content || (await gh('/git/blobs/' + result.sha)).content;
  const content = Buffer.from(raw, 'base64').toString('utf8');
  fileCache.set(cacheKey, { content, at: Date.now() });
  return content;
}

export async function projectMap() {
  const paths = await tree();
  const groups = [
    ['Studio', p => p.startsWith('studio/')],
    ['Game application', p => /^(app|src|components|pages)\//.test(p)],
    ['Supabase migrations', p => p.startsWith('supabase/migrations/')],
    ['Supabase functions', p => p.startsWith('supabase/functions/')],
    ['Documentation', p => /(^|\/)(README|CLAUDE|AGENTS)|^docs\//i.test(p)],
    ['Tests and tooling', p => /^(tests?|tools|\.github)\//.test(p)]
  ];
  const sections = groups.map(([name, match]) => {
    const files = paths.filter(match);
    return { name, count: files.length, examples: files.slice(0, 18) };
  }).filter(section => section.count);
  const migrations = paths.filter(p => p.startsWith('supabase/migrations/') && p.endsWith('.sql')).sort();
  return {
    repository: 'arpitpalod/airline-game',
    branch: sourceRef(),
    total_files: paths.length,
    sections,
    migration_count: migrations.length,
    latest_migrations: migrations.slice(-8),
    primary_documents: ['docs/SPEC.md', 'CLAUDE.md'].filter(p => paths.includes(p)),
    note: 'This is a live repository map. File contents are retrieved on demand; no code is copied into a separate database.'
  };
}

function matchingLines(path, content, terms, cap = 12) {
  const lines = content.split('\n');
  const matches = [];
  for (let i = 0; i < lines.length; i++) {
    const points = score(lines[i], terms);
    if (points) matches.push({ line: i + 1, points, text: lines[i].slice(0, 260) });
  }
  return matches.sort((a, b) => b.points - a.points).slice(0, cap).map(m => `${path}:${m.line}: ${m.text}`);
}

export async function searchProject(query, { max_chars = 12000 } = {}) {
  const terms = [...new Set(tokens(query))].slice(0, 12);
  if (!terms.length) throw new Error('Enter a more specific search phrase.');
  const paths = await tree();
  const docs = ['docs/SPEC.md', 'CLAUDE.md', 'README.md'].filter(p => paths.includes(p));
  const docResults = [];
  for (const path of docs) {
    const content = await readRepoFile(path);
    docResults.push(...matchingLines(path, content, terms, path === 'docs/SPEC.md' ? 16 : 8));
  }

  const candidates = paths
    .filter(p => /\.(js|jsx|ts|tsx|sql|md|json|yml|yaml)$/.test(p))
    .filter(p => !p.includes('node_modules/') && !p.startsWith('.git/'))
    .map(path => ({ path, points: score(path.replace(/[._/-]/g, ' '), terms) }))
    .filter(item => item.points > 0)
    .sort((a, b) => b.points - a.points || a.path.localeCompare(b.path))
    .slice(0, 7);

  const codeResults = [];
  for (const candidate of candidates) {
    if (docs.includes(candidate.path)) continue;
    try {
      const content = await readRepoFile(candidate.path);
      codeResults.push(...matchingLines(candidate.path, content, terms, 5));
    } catch (error) {
      codeResults.push(`${candidate.path}: unable to read file (${error.message})`);
    }
  }

  let database;
  try { database = await searchDatabaseCatalogue(query, { max_chars: 5000, dependency_depth: 1 }); }
  catch (error) { database = { unavailable: error.message }; }

  const result = {
    query,
    live_database_matches: database,
    repository_docs: docResults.slice(0, 18),
    code_files_considered: candidates.map(c => c.path),
    code_matches: codeResults.slice(0, 16),
    guidance: 'Use docs/SPEC.md as the game-rules source of truth and CLAUDE.md for build constraints. Database context is selected by semantic relevance and foreign-key dependencies within a character budget, not a fixed table count. Business dictionary entries carry draft status, confidence and source evidence; verify uncertain meanings against the referenced code and rules. Repository results describe committed code; database results describe the current live schema. If they disagree, report the discrepancy rather than silently choosing one.'
  };
  // Keep the result valid JSON: trim low-priority repository excerpts rather
  // than slicing the serialized string in the middle of an object.
  const contextBudget = Math.max(4000, Math.min(16000, Number(max_chars) || 12000));
  while (JSON.stringify(result).length > contextBudget && result.code_matches.length) result.code_matches.pop();
  while (JSON.stringify(result).length > contextBudget && result.repository_docs.length) result.repository_docs.pop();
  while (JSON.stringify(result).length > contextBudget && result.code_files_considered.length) result.code_files_considered.pop();
  if (JSON.stringify(result).length > contextBudget) {
    result.live_database_matches = {
      access_mode: database.access_mode,
      schema_scope: database.schema_scope,
      total_schema_tables: database.total_schema_tables,
      total_schema_columns: database.total_schema_columns,
      dictionary_status: database.dictionary_status,
      matched_tables: (database.matched_tables || []).map(table => ({
        table_name: table.table_name,
        business_domain: table.business_domain,
        business_description: table.business_description,
        columns: (table.columns || []).map(column => ({
          column_name: column.column_name,
          data_type: column.data_type,
          business_definition: column.business_definition,
          definition_status: column.definition_status
        }))
      })),
      related_foreign_keys: database.related_foreign_keys || [],
      note: 'Compact context summary. Use search_database_context or inspect_business_dictionary for expansion.'
    };
  }
  return JSON.stringify(result, null, 2);
}
