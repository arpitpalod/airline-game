import pg from 'pg';
import { loadDataDictionary, searchDataDictionary, inspectDataDictionary } from './data-dictionary.js';

const { Pool } = pg;
let pool;
let cachedSpec;
let cachedAt = 0;

const base = () => String(process.env.SUPABASE_URL || '').replace(/\/$/, '');
const key = () => process.env.SUPABASE_ANON_KEY || '';
const directUrl = () => process.env.STUDIO_DATABASE_URL || '';

function config() {
  if (directUrl()) return;
  if (!base() || !key()) throw new Error('Database connection is not configured for this preview. Add STUDIO_DATABASE_URL to the Vercel Preview environment.');
}

function dbPool() {
  if (!directUrl()) throw new Error('Direct database access is not configured. Add STUDIO_DATABASE_URL to the Vercel Preview environment.');
  if (!pool) {
    pool = new Pool({
      connectionString: directUrl(),
      ssl: { rejectUnauthorized: false },
      max: 1,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 8_000,
      statement_timeout: 10_000,
      query_timeout: 12_000,
      application_name: 'airline-dev-studio-readonly'
    });
    pool.on('error', () => {});
  }
  return pool;
}

async function withReadOnly(run) {
  const client = await dbPool().connect();
  let inTransaction = false;
  try {
    await client.query('BEGIN READ ONLY');
    inTransaction = true;
    const result = await run(client);
    await client.query('COMMIT');
    inTransaction = false;
    return result;
  } catch (error) {
    if (inTransaction) {
      try { await client.query('ROLLBACK'); } catch {}
    }
    throw error;
  } finally {
    client.release();
  }
}

const trim = value => {
  const out = JSON.stringify(value, null, 2);
  return out.length > 14_000 ? out.slice(0, 14_000) + '\n...[output truncated]' : out;
};
const quoteIdent = value => '"' + String(value).replace(/"/g, '""') + '"';
const allowedOperators = new Set(['eq','neq','gt','gte','lt','lte','is','like','ilike']);
const sqlOperators = { eq: '=', neq: '<>', gt: '>', gte: '>=', lt: '<', lte: '<=', is: 'IS NOT DISTINCT FROM', like: 'LIKE', ilike: 'ILIKE' };

async function directInspect(section = 'all', tableName) {
  return withReadOnly(async client => {
    const tablesResult = await client.query(`
      SELECT n.nspname AS schema, c.relname AS table,
             CASE c.relkind WHEN 'r' THEN 'BASE TABLE' WHEN 'p' THEN 'PARTITIONED TABLE'
               WHEN 'v' THEN 'VIEW' WHEN 'm' THEN 'MATERIALIZED VIEW' WHEN 'f' THEN 'FOREIGN TABLE' END AS table_type,
             count(a.attnum)::int AS column_count
      FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      LEFT JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
      WHERE n.nspname IN ('public','game') AND c.relkind IN ('r','p','v','m','f')
      GROUP BY n.nspname,c.relname,c.relkind
      ORDER BY n.nspname,c.relname
    `);
    if (section === 'tables') return trim({ schemas: ['public','game'], access_mode: 'direct read-only role (BYPASSRLS)', tables: tablesResult.rows });

    if (section === 'table') {
      const requested = String(tableName || '');
      const parts = requested.includes('.') ? requested.split('.') : ['public', requested];
      const schema = parts[0], name = parts[1];
      if (parts.length !== 2 || !['public','game'].includes(schema) || !/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(String(name || '')))
        throw new Error('Pass a table name or schema-qualified name such as game.aircraft from inspect_database(section="tables").');
      const exists = tablesResult.rows.some(row => row.schema === schema && row.table === name);
      if (!exists) throw new Error('Unknown table in the public or game schema. Run inspect_database(section="tables") first.');
      const columns = await client.query(`
        SELECT a.attname AS name, format_type(a.atttypid,a.atttypmod) AS data_type, t.typname AS udt_name,
               NOT a.attnotnull AS is_nullable, pg_get_expr(ad.adbin,ad.adrelid) AS column_default,
               EXISTS (SELECT 1 FROM pg_constraint pk WHERE pk.conrelid=c.oid AND pk.contype='p' AND a.attnum=ANY(pk.conkey)) AS primary_key,
               col_description(c.oid,a.attnum) AS description
        FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_type t ON t.oid=a.atttypid
        LEFT JOIN pg_attrdef ad ON ad.adrelid=c.oid AND ad.adnum=a.attnum
        WHERE n.nspname=$1 AND c.relname=$2 AND a.attnum>0 AND NOT a.attisdropped
        ORDER BY a.attnum
      `, [schema, name]);
      return { schema, table: name, columns: columns.rows, access_mode: 'direct read-only role (BYPASSRLS)', note: 'Schema metadata only. query_database remains limited to public tables.' };
    }

    if (section === 'relationships' || section === 'all') {
      const rel = await client.query(`
        SELECT n.nspname AS schema, c.relname AS table, a.attname AS column,
               rn.nspname AS referenced_schema, rc.relname AS referenced_table, ra.attname AS referenced_column,
               con.conname AS constraint_name
        FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace
        JOIN LATERAL unnest(con.conkey) WITH ORDINALITY src(attnum,ord) ON true
        JOIN LATERAL unnest(con.confkey) WITH ORDINALITY dst(attnum,ord) ON dst.ord=src.ord
        JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=src.attnum
        JOIN pg_class rc ON rc.oid=con.confrelid JOIN pg_namespace rn ON rn.oid=rc.relnamespace
        JOIN pg_attribute ra ON ra.attrelid=rc.oid AND ra.attnum=dst.attnum
        WHERE con.contype='f' AND n.nspname IN ('public','game')
        ORDER BY n.nspname,c.relname,src.ord
      `);
      if (section === 'relationships') return trim({ relationships: rel.rows, access_mode: 'direct read-only role (BYPASSRLS)' });
      const funcs = await client.query(`
        SELECT p.proname AS name, n.nspname AS schema,
               pg_get_function_identity_arguments(p.oid) AS arguments,
               pg_get_function_result(p.oid) AS returns
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname IN ('public','game') AND p.prokind='f'
        ORDER BY n.nspname,p.proname
      `);
      return trim({ schemas: ['public','game'], access_mode: 'direct read-only role (BYPASSRLS)',
        tables: tablesResult.rows, relationships: rel.rows, functions: funcs.rows });
    }

    if (section === 'functions') {
      const funcs = await client.query(`
        SELECT p.proname AS name, n.nspname AS schema,
               pg_get_function_identity_arguments(p.oid) AS arguments,
               pg_get_function_result(p.oid) AS returns
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname IN ('public','game') AND p.prokind='f'
        ORDER BY n.nspname,p.proname
      `);
      return trim({ functions: funcs.rows, access_mode: 'direct read-only role (BYPASSRLS)' });
    }
    return trim({ schemas: ['public','game'], access_mode: 'direct read-only role (BYPASSRLS)', tables: tablesResult.rows });
  });
}

async function directQuery({ schema = 'public', table, columns = ['*'], filters = [], limit = 30 }) {
  if (!['public', 'game'].includes(schema)) throw new Error('Only public and game schemas are supported.');
  if (!/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(String(table || ''))) throw new Error('Invalid table name.');
  return withReadOnly(async client => {
    const exists = await client.query(
      "SELECT 1 FROM information_schema.tables WHERE table_schema = $1 AND table_name = $2 AND table_type IN ('BASE TABLE', 'VIEW', 'FOREIGN')",
      [schema, table]
    );
    if (!exists.rowCount) throw new Error('Unknown table in the selected schema. Run inspect_database(section=\"tables\") first.');
    const columnResult = await client.query(
      "SELECT column_name FROM information_schema.columns WHERE table_schema = $1 AND table_name = $2",
      [schema, table]
    );
    const known = new Set(columnResult.rows.map(row => row.column_name));
    const selected = !Array.isArray(columns) || columns.length === 0 || (columns.length === 1 && columns[0] === '*') ? '*' : columns;
    if (selected !== '*' && (!Array.isArray(selected) || selected.length > 80 || selected.some(c => typeof c !== 'string' || !known.has(c))))
      throw new Error('One or more selected columns are not in the table schema.');
    const projection = selected === '*' ? '*' : selected.map(quoteIdent).join(', ');
    const values = [];
    const where = [];
    for (const filter of (Array.isArray(filters) ? filters : []).slice(0, 20)) {
      if (!filter || !known.has(filter.column) || !allowedOperators.has(filter.operator))
        throw new Error('Invalid filter. Use a known column and one of eq, neq, gt, gte, lt, lte, is, like, ilike.');
      values.push(filter.value == null ? null : String(filter.value));
      where.push(quoteIdent(filter.column) + ' ' + sqlOperators[filter.operator] + ' $' + values.length);
    }
    const safeLimit = Math.max(1, Math.min(100, Number(limit) || 30));
    values.push(safeLimit);
    const sql = 'SELECT ' + projection + ' FROM ' + quoteIdent(schema) + '.' + quoteIdent(table)
      + (where.length ? ' WHERE ' + where.join(' AND ') : '')
      + ' LIMIT $' + values.length;
    const result = await client.query(sql, values);
    return trim({
      schema, table,
      rows_returned: result.rows.length,
      limit: safeLimit,
      access_mode: 'direct read-only role (BYPASSRLS)',
      rls_note: 'This dedicated database role has BYPASSRLS, so results can include rows hidden from application users by RLS. The connection is read-only and each request runs in a READ ONLY transaction.',
      rows: result.rows
    });
  });
}

// Keep the existing REST path as a safe fallback until STUDIO_DATABASE_URL is configured.
async function restSpec() {
  config();
  if (cachedSpec && Date.now() - cachedAt < 60_000) return cachedSpec;
  const r = await fetch(base() + '/rest/v1/', {
    headers: { apikey: key(), Authorization: 'Bearer ' + key(), Accept: 'application/openapi+json' },
    signal: AbortSignal.timeout(10_000), cache: 'no-store'
  });
  if (!r.ok) throw new Error('Supabase schema request failed (' + r.status + '). Check API exposure and credentials.');
  cachedSpec = await r.json();
  cachedAt = Date.now();
  return cachedSpec;
}
const definitions = s => s.definitions || s.components?.schemas || {};
const paths = s => s.paths || {};

async function restInspect(section = 'all', tableName) {
  const s = await restSpec();
  const defs = definitions(s), p = paths(s);
  const exposed = Object.entries(p).filter(([path, methods]) => !path.startsWith('/rpc/') && methods.get);
  const tables = exposed.map(([path]) => {
    const name = path.replace(/^\//, '');
    const definition = defs[name] || {};
    return { table: name, description: definition.description || '', column_count: Object.keys(definition.properties || {}).length };
  });
  const functions = Object.keys(p).filter(path => path.startsWith('/rpc/')).map(path => ({ name: path.slice(5), methods: Object.keys(p[path] || {}) }));
  if (section === 'functions') return trim({ functions, access_mode: 'anon REST fallback (RLS applies)' });
  if (section === 'table') {
    if (!tableName || !p['/' + tableName]?.get) throw new Error('Pass a table name from inspect_database(section="tables").');
    const definition = defs[tableName] || {};
    return trim({ table: tableName, description: definition.description || '', columns: Object.entries(definition.properties || {}).map(([column, v]) => ({
      name: column, type: v.format || v.type || 'unknown', nullable: !(definition.required || []).includes(column),
      description: v.description || undefined, reference: v.$ref || undefined
    })), primary_key: definition['x-primary-key'] || undefined, access_mode: 'anon REST fallback (RLS applies)' });
  }
  if (section === 'tables') return trim({ schema: s.info, tables, access_mode: 'anon REST fallback (RLS applies)' });
  if (section === 'relationships') return trim({
    note: 'The REST API schema may not expose every relationship.',
    tables: exposed.map(([path]) => {
      const name = path.replace(/^\//, ''), definition = defs[name] || {};
      return { table: name, columns: Object.entries(definition.properties || {}).filter(([, v]) => v.$ref).map(([column, v]) => ({ column, reference: v.$ref })) };
    }),
    access_mode: 'anon REST fallback (RLS applies)'
  });
  return trim({ schema: s.info, tables, functions, access_mode: 'anon REST fallback (RLS applies)' });
}

async function restQueryDatabase({ table, columns = ['*'], filters = [], limit = 30 }) {
  const s = await restSpec(), defs = definitions(s), p = paths(s), tablePath = '/' + String(table || '');
  if (!/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(String(table || '')) || !p[tablePath]?.get)
    throw new Error('Unknown or non-exposed public table. Run inspect_database first.');
  const known = new Set(Object.keys((defs[table] || {}).properties || {}));
  const selected = !Array.isArray(columns) || columns.length === 0 || (columns.length === 1 && columns[0] === '*') ? '*' : columns;
  if (selected !== '*' && (!Array.isArray(selected) || selected.some(c => !known.has(c))))
    throw new Error('One or more selected columns are not in the table schema.');
  const params = new URLSearchParams({ select: Array.isArray(selected) ? selected.join(',') : selected, limit: String(Math.max(1, Math.min(100, Number(limit) || 30))) });
  for (const f of filters || []) {
    if (!f || !known.has(f.column) || !allowedOperators.has(f.operator)) throw new Error('Invalid filter.');
    params.set(f.column, f.operator + '.' + String(f.value));
  }
  const r = await fetch(base() + '/rest/v1/' + encodeURIComponent(table) + '?' + params.toString(), {
    headers: { apikey: key(), Authorization: 'Bearer ' + key(), Accept: 'application/json' },
    signal: AbortSignal.timeout(10_000), cache: 'no-store'
  });
  const body = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error('Supabase query failed (' + r.status + '): ' + (body.message || body.details || body.hint || 'Check RLS and table grants.'));
  return trim({ table, rows_returned: Array.isArray(body) ? body.length : 0, limit: params.get('limit'), access_mode: 'anon REST fallback (RLS applies)', rows: body });
}


let catalogueCache;
let catalogueCachedAt = 0;

export async function searchDatabaseCatalogue(query, options = {}) {
  if (!directUrl()) return { access_mode: 'anon REST fallback (RLS applies)', note: 'Direct catalogue search is unavailable without STUDIO_DATABASE_URL. Use inspect_database instead.' };
  const maxChars = Math.max(6000, Math.min(42000, Number(options.max_chars) || 18000));
  const requestedDepth = Number(options.dependency_depth);
  const dependencyDepth = Math.max(0, Math.min(3, Number.isFinite(requestedDepth) ? requestedDepth : 2));
  if (!catalogueCache || Date.now() - catalogueCachedAt > 60_000) {
    catalogueCache = await withReadOnly(async client => {
      const [tables, columns, relationships, functions] = await Promise.all([
        client.query(`SELECT n.nspname AS schema_name, c.relname AS table_name,
            CASE c.relkind WHEN 'r' THEN 'BASE TABLE' WHEN 'p' THEN 'PARTITIONED TABLE' WHEN 'v' THEN 'VIEW'
              WHEN 'm' THEN 'MATERIALIZED VIEW' WHEN 'f' THEN 'FOREIGN TABLE' END AS table_type,
            obj_description(c.oid, 'pg_class') AS database_description
          FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname IN ('public','game') AND c.relkind IN ('r','p','v','m','f')
          ORDER BY n.nspname,c.relname`),
        client.query(`SELECT n.nspname AS schema_name, c.relname AS table_name, a.attname AS column_name,
            format_type(a.atttypid,a.atttypmod) AS data_type, t.typname AS udt_name,
            NOT a.attnotnull AS is_nullable, pg_get_expr(ad.adbin,ad.adrelid) AS column_default,
            col_description(c.oid,a.attnum) AS database_description
          FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
          JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_type t ON t.oid=a.atttypid
          LEFT JOIN pg_attrdef ad ON ad.adrelid=c.oid AND ad.adnum=a.attnum
          WHERE n.nspname IN ('public','game') AND c.relkind IN ('r','p','v','m','f')
            AND a.attnum>0 AND NOT a.attisdropped
          ORDER BY n.nspname,c.relname,a.attnum`),
        client.query(`SELECT n.nspname AS schema_name, c.relname AS table_name, a.attname AS column_name,
            rn.nspname AS referenced_schema, rc.relname AS referenced_table, ra.attname AS referenced_column
          FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
          JOIN pg_namespace n ON n.oid=c.relnamespace
          JOIN LATERAL unnest(con.conkey) WITH ORDINALITY src(attnum,ord) ON true
          JOIN LATERAL unnest(con.confkey) WITH ORDINALITY dst(attnum,ord) ON dst.ord=src.ord
          JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=src.attnum
          JOIN pg_class rc ON rc.oid=con.confrelid JOIN pg_namespace rn ON rn.oid=rc.relnamespace
          JOIN pg_attribute ra ON ra.attrelid=rc.oid AND ra.attnum=dst.attnum
          WHERE con.contype='f' AND n.nspname IN ('public','game')
          ORDER BY n.nspname,c.relname,src.ord`),
        client.query(`SELECT p.proname AS name, pg_get_function_identity_arguments(p.oid) AS arguments, pg_get_function_result(p.oid) AS returns
          FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN ('public','game') AND p.prokind = 'f' ORDER BY p.proname`)
      ]);
      return { tables: tables.rows, columns: columns.rows, relationships: relationships.rows, functions: functions.rows };
    });
    catalogueCachedAt = Date.now();
  }

  const dictionary = await loadDataDictionary();
  const dictionaryByName = new Map((dictionary.tables || []).map(table => [table.qualified_name || ((table.schema || 'public') + '.' + table.name), table]));
  const terms = [...new Set(String(query || '').toLowerCase().match(/[a-z0-9_]+/g) || [])].filter(t => t.length > 2).slice(0, 24);
  if (!terms.length) return { access_mode: 'direct read-only role (BYPASSRLS)', note: 'No searchable terms supplied.' };
  const score = value => {
    const hay = String(value || '').toLowerCase();
    return terms.reduce((n, term) => n + (hay.includes(term) ? hay.split(term).length - 1 : 0), 0);
  };
  const scores = new Map();
  for (const row of catalogueCache.tables) {
    const tableKey = row.schema_name + '.' + row.table_name;
    const dictionaryEntry = dictionaryByName.get(tableKey);
    const points = score([row.schema_name, row.table_name, row.database_description, dictionaryEntry?.domain, dictionaryEntry?.description, dictionaryEntry?.purpose, ...(dictionaryEntry?.relationships || []).map(edge => edge.business_meaning)].join(' '));
    if (points) scores.set(tableKey, points + 2);
  }
  for (const row of catalogueCache.columns) {
    const dictionaryEntry = dictionaryByName.get(row.schema_name + '.' + row.table_name);
    const definition = dictionaryEntry?.columns?.find(column => column.name === row.column_name);
    const points = score([row.schema_name, row.table_name, row.column_name, row.data_type, row.database_description, definition?.description, definition?.semantic_role, definition?.units].join(' '));
    if (points) scores.set(row.schema_name + '.' + row.table_name, (scores.get(row.schema_name + '.' + row.table_name) || 0) + points);
  }
  for (const row of catalogueCache.relationships) {
    const points = score(Object.values(row).join(' '));
    if (points) {
      const sourceKey = row.schema_name + '.' + row.table_name;
      const targetKey = row.referenced_schema + '.' + row.referenced_table;
      scores.set(sourceKey, (scores.get(sourceKey) || 0) + points);
      scores.set(targetKey, (scores.get(targetKey) || 0) + points);
    }
  }

  // Rank semantic matches first, then expand through real FK dependencies.
  const ranked = [...scores.entries()].sort((a,b) => b[1]-a[1] || a[0].localeCompare(b[0]));
  const adjacency = new Map();
  for (const edge of catalogueCache.relationships) {
    const sourceKey = edge.schema_name + '.' + edge.table_name;
    const targetKey = edge.referenced_schema + '.' + edge.referenced_table;
    if (!adjacency.has(sourceKey)) adjacency.set(sourceKey, new Set());
    if (!adjacency.has(targetKey)) adjacency.set(targetKey, new Set());
    adjacency.get(sourceKey).add(targetKey);
    adjacency.get(targetKey).add(sourceKey);
  }
  const selected = new Set();
  const selectedRows = [];
  let used = 0;
  const addTable = (name, limit = maxChars) => {
    if (selected.has(name)) return false;
    const table = catalogueCache.tables.find(row => row.schema_name + '.' + row.table_name === name);
    if (!table) return false;
    const entry = dictionaryByName.get(name);
    const columns = catalogueCache.columns.filter(row => row.schema_name === table.schema_name && row.table_name === table.table_name).map(row => {
      const definition = entry?.columns?.find(column => column.name === row.column_name);
      return { ...row, business_definition: definition?.description || null, semantic_role: definition?.semantic_role || null,
        units: definition?.units ?? null, definition_status: definition?.status || 'undocumented',
        definition_confidence: definition?.confidence || 'unknown', source_evidence: definition?.source_evidence || [] };
    });
    const item = { ...table, qualified_name: name, business_domain: entry?.domain || 'undocumented', business_description: entry?.description || null,
      business_purpose: entry?.purpose || null, business_relationships: entry?.relationships || [], definition_status: entry?.status || 'undocumented',
      definition_confidence: entry?.confidence || 'unknown', columns };
    const size = JSON.stringify(item).length;
    if (used + size > limit) return false;
    selected.add(name); selectedRows.push(item); used += size;
    return true;
  };
  // Reserve roughly 30% of the budget for FK-connected dependencies so
  // direct keyword matches cannot crowd out the tables they depend on.
  const directBudget = Math.floor(maxChars * 0.7);
  for (const [name] of ranked) addTable(name, directBudget);
  if (!selected.size && ranked.length) addTable(ranked[0][0], maxChars);
  let frontier = [...selected];
  for (let depth = 0; depth < dependencyDepth && frontier.length; depth++) {
    const next = [];
    for (const name of frontier) {
      const neighbors = [...(adjacency.get(name) || [])].sort((a,b) => (scores.get(b)||0)-(scores.get(a)||0));
      for (const neighbor of neighbors) if (!selected.has(neighbor) && addTable(neighbor, maxChars)) next.push(neighbor);
    }
    frontier = next;
  }
  // Use any remaining budget for additional direct matches after dependency expansion.
  for (const [name] of ranked) addTable(name, maxChars);
  const selectedNames = new Set(selected);
  const relationships = catalogueCache.relationships.filter(row => selectedNames.has(row.schema_name + '.' + row.table_name) || selectedNames.has(row.referenced_schema + '.' + row.referenced_table));
  const functions = catalogueCache.functions.map(row => ({ ...row, score: score(Object.values(row).join(' ')) }))
    .filter(row => row.score > 0).sort((a,b) => b.score-a.score).slice(0, 30);
  const dictionaryMatches = await searchDataDictionary(query, { limit: 30, max_chars: 4000 });
  return {
    access_mode: 'direct read-only role (BYPASSRLS)',
    schema_scope: ['public','game'],
    total_schema_tables: catalogueCache.tables.length,
    total_schema_columns: catalogueCache.columns.length,
    dictionary_status: dictionary.status || 'not_generated',
    dictionary_generated_at: dictionary.generated_at || null,
    matched_tables: selectedRows,
    matched_table_count: selectedRows.length,
    dependency_expansion_depth: dependencyDepth,
    related_foreign_keys: relationships,
    matched_functions: functions,
    dictionary_matches: dictionaryMatches,
    context_chars: used,
    context_char_budget: maxChars,
    omitted_relevant_tables: ranked.filter(([name]) => !selectedNames.has(name)).map(([name]) => name)
  };
}

export async function inspectDatabase(section = 'all', tableName) {
  return directUrl() ? directInspect(section, tableName) : restInspect(section, tableName);
}
export async function searchProjectMemory(query, category = null) {
  if (!directUrl()) throw new Error('Project memory search requires the direct read-only database connection.');
  const text = String(query || '').trim().slice(0, 1200);
  if (text.length < 2) throw new Error('Enter a more specific project-memory search phrase.');
  return withReadOnly(async client => {
    const result = await client.query('SELECT id, category, title, body, why, status, approved_at FROM memory.search($1, $2, false)', [text, category || null]);
    return trim({
      query: text,
      scope: 'approved project memory only; historical and draft entries are excluded',
      entries: result.rows,
      provenance_note: 'The current memory.search contract does not return source records. Treat entries as contextual memory and verify material claims against their underlying project artefacts.'
    });
  });
}

export async function queryDatabase(args) {
  if (!directUrl() && args?.schema && args.schema !== 'public') throw new Error('The REST fallback supports public tables only; game schema row reads require direct read-only database access.');
  return directUrl() ? directQuery(args) : restQueryDatabase(args);
}


export async function getDatabaseCatalogue() {
  if (!directUrl()) {
    return JSON.stringify({
      note: 'The complete live PostgreSQL catalogue requires STUDIO_DATABASE_URL. The REST fallback exposes only the API schema.',
      schema: await inspectDatabase('all')
    }, null, 2);
  }
  return withReadOnly(async client => {
    const [tables, columns, relationships, functions] = await Promise.all([
      client.query(`SELECT n.nspname AS schema, c.relname AS table,
          CASE c.relkind WHEN 'r' THEN 'BASE TABLE' WHEN 'p' THEN 'PARTITIONED TABLE'
            WHEN 'v' THEN 'VIEW' WHEN 'm' THEN 'MATERIALIZED VIEW' WHEN 'f' THEN 'FOREIGN TABLE' END AS table_type,
          obj_description(c.oid,'pg_class') AS description
        FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname IN ('public','game') AND c.relkind IN ('r','p','v','m','f')
        ORDER BY n.nspname,c.relname`),
      client.query(`SELECT n.nspname AS schema, c.relname AS table, a.attname AS column,
          a.attnum AS ordinal_position, format_type(a.atttypid,a.atttypmod) AS data_type, t.typname AS postgres_type,
          NOT a.attnotnull AS nullable, pg_get_expr(ad.adbin,ad.adrelid) AS column_default,
          EXISTS (SELECT 1 FROM pg_constraint pk WHERE pk.conrelid=c.oid AND pk.contype='p' AND a.attnum=ANY(pk.conkey)) AS primary_key,
          col_description(c.oid,a.attnum) AS description
        FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_type t ON t.oid=a.atttypid
        LEFT JOIN pg_attrdef ad ON ad.adrelid=c.oid AND ad.adnum=a.attnum
        WHERE n.nspname IN ('public','game') AND c.relkind IN ('r','p','v','m','f')
          AND a.attnum>0 AND NOT a.attisdropped
        ORDER BY n.nspname,c.relname,a.attnum`),
      client.query(`SELECT n.nspname AS schema, c.relname AS table, a.attname AS column,
          rn.nspname AS referenced_schema, rc.relname AS referenced_table, ra.attname AS referenced_column
        FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace
        JOIN LATERAL unnest(con.conkey) WITH ORDINALITY src(attnum,ord) ON true
        JOIN LATERAL unnest(con.confkey) WITH ORDINALITY dst(attnum,ord) ON dst.ord=src.ord
        JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=src.attnum
        JOIN pg_class rc ON rc.oid=con.confrelid JOIN pg_namespace rn ON rn.oid=rc.relnamespace
        JOIN pg_attribute ra ON ra.attrelid=rc.oid AND ra.attnum=dst.attnum
        WHERE con.contype='f' AND n.nspname IN ('public','game')
        ORDER BY n.nspname,c.relname,src.ord`),
      client.query(`SELECT p.proname AS name, n.nspname AS schema,
          pg_get_function_identity_arguments(p.oid) AS arguments, pg_get_function_result(p.oid) AS returns
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname IN ('public','game') AND p.prokind='f'
        ORDER BY n.nspname,p.proname`)
    ]);
    const payload = {
      scope: 'Complete project schema metadata for public and game: relations, columns, primary keys, foreign keys and function signatures. No table rows.',
      schemas: ['public','game'],
      access_mode: 'direct read-only studio_reader role (BYPASSRLS)',
      tables: tables.rows,
      columns: columns.rows,
      relationships: relationships.rows,
      functions: functions.rows
    };
    const result = { ...payload, truncated: false, omitted: { columns: 0, relationships: 0, functions: 0 } };
    let serialized = JSON.stringify(result, null, 2);
    for (const key of ['columns', 'relationships', 'functions']) {
      while (serialized.length > 60000 && result[key].length) {
        result[key].pop();
        result.omitted[key]++;
        result.truncated = true;
        serialized = JSON.stringify(result, null, 2);
      }
      if (serialized.length <= 60000) break;
    }
    return serialized;
  });
}
