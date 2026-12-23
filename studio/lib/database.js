const base = () => String(process.env.SUPABASE_URL || '').replace(/\/$/, '');
const key = () => process.env.SUPABASE_ANON_KEY || '';
let cachedSpec;
let cachedAt = 0;

function config() {
  if (!base() || !key()) throw new Error('Database connection is not configured for this preview. Add SUPABASE_URL and SUPABASE_ANON_KEY to the Vercel Preview environment.');
}
async function spec() {
  config();
  if (cachedSpec && Date.now() - cachedAt < 60_000) return cachedSpec;
  const r = await fetch(base() + '/rest/v1/', {
    headers: { apikey: key(), Authorization: 'Bearer ' + key(), Accept: 'application/openapi+json' },
    signal: AbortSignal.timeout(10_000),
    cache: 'no-store'
  });
  if (!r.ok) throw new Error('Supabase schema request failed (' + r.status + '). Check API exposure and credentials.');
  cachedSpec = await r.json();
  cachedAt = Date.now();
  return cachedSpec;
}
const definitions = s => s.definitions || s.components?.schemas || {};
const paths = s => s.paths || {};
const trim = value => {
  const out = JSON.stringify(value, null, 2);
  return out.length > 14_000 ? out.slice(0, 14_000) + '\n...[output truncated]' : out;
};

export async function inspectDatabase(section = 'all') {
  const s = await spec();
  const defs = definitions(s);
  const p = paths(s);
  const tables = Object.entries(defs).map(([name, d]) => ({
    table: name,
    description: d.description || '',
    columns: Object.entries(d.properties || {}).map(([column, v]) => ({
      name: column, type: v.format || v.type || 'unknown',
      nullable: !(d.required || []).includes(column),
      description: v.description || undefined,
      reference: v.$ref || undefined
    })),
    primary_key: d['x-primary-key'] || undefined
  })).filter(t => t.columns.length);
  const functions = Object.keys(p).filter(path => path.startsWith('/rpc/')).map(path => ({
    name: path.slice(5), methods: Object.keys(p[path] || {})
  }));
  const resources = Object.entries(p).filter(([path, methods]) =>
    !path.startsWith('/rpc/') && methods.get
  ).map(([path]) => path.replace(/^\//, ''));
  if (section === 'functions') return trim({ functions });
  if (section === 'tables') return trim({ schema: s.info, tables });
  if (section === 'relationships') return trim({
    note: 'PostgREST relationship metadata is represented in the exposed OpenAPI schema. Inspect table definitions and column references below.',
    tables: tables.map(t => ({ table: t.table, columns: t.columns.filter(c => c.reference) }))
  });
  return trim({ schema: s.info, resources, tables, functions });
}

export async function queryDatabase({ table, columns = ['*'], filters = [], limit = 30 }) {
  const s = await spec();
  const defs = definitions(s);
  const p = paths(s);
  const tablePath = '/' + String(table || '');
  if (!/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(String(table || '')) || !p[tablePath]?.get)
    throw new Error('Unknown or non-exposed public table. Run inspect_database first.');
  const known = new Set(Object.keys((defs[table] || {}).properties || {}));
  const selected = !Array.isArray(columns) || columns.length === 0 || (columns.length === 1 && columns[0] === '*') ? '*' : columns;
  if (selected !== '*' && (!Array.isArray(selected) || selected.some(c => !known.has(c))))
    throw new Error('One or more selected columns are not in the table schema.');
  const params = new URLSearchParams({ select: Array.isArray(selected) ? selected.join(',') : selected, limit: String(Math.max(1, Math.min(100, Number(limit) || 30))) });
  for (const f of filters || []) {
    if (!f || !known.has(f.column) || !['eq','neq','gt','gte','lt','lte','is','like','ilike'].includes(f.operator))
      throw new Error('Invalid filter. Use a known column and one of eq, neq, gt, gte, lt, lte, is, like, ilike.');
    params.set(f.column, f.operator + '.' + String(f.value));
  }
  const r = await fetch(base() + '/rest/v1/' + encodeURIComponent(table) + '?' + params.toString(), {
    headers: { apikey: key(), Authorization: 'Bearer ' + key(), Accept: 'application/json' },
    signal: AbortSignal.timeout(10_000),
    cache: 'no-store'
  });
  const body = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error('Supabase query failed (' + r.status + '): ' + (body.message || body.details || body.hint || 'Check RLS and table grants.'));
  return trim({ table, rows_returned: Array.isArray(body) ? body.length : 0, limit: params.get('limit'), rls_note: 'Results are subject to the database role and Row Level Security policies applied to the publishable/anon key.', rows: body });
}
