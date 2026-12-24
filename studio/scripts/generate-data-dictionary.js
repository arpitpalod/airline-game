import pg from 'pg';
import { execFileSync } from 'node:child_process';
import { mkdir, writeFile } from 'node:fs/promises';

const { Pool } = pg;
const databaseUrl = process.env.STUDIO_DATABASE_URL;
const apiKey = process.env.OPENROUTER_API_KEY;
const model = process.env.DICTIONARY_MODEL || 'anthropic/claude-sonnet-5.6';
if (!databaseUrl || !apiKey) throw new Error('STUDIO_DATABASE_URL and OPENROUTER_API_KEY are required.');
const pool = new Pool({ connectionString: databaseUrl, ssl: { rejectUnauthorized: false }, max: 1, connectionTimeoutMillis: 15000, statement_timeout: 30000, application_name: 'airline-data-dictionary-generator' });

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
function sourceEvidence(table, columns) {
  const terms = [table, ...columns.map(c => c.name)];
  try {
    const output = execFileSync('git', ['grep', '-n', '-I', '-F', ...terms.flatMap(term => ['-e', term]), '--', 'app', 'supabase', 'docs', 'CLAUDE.md'], { encoding: 'utf8', maxBuffer: 3 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'] });
    return output.split('\n').filter(Boolean).slice(0, 120).map(line => line.slice(0, 420)).join('\n').slice(0, 22000);
  } catch (error) {
    return String(error.stdout || '').split('\n').filter(Boolean).slice(0, 120).map(line => line.slice(0, 420)).join('\n').slice(0, 22000);
  }
}

async function describe(table) {
  const evidence = sourceEvidence(table.name, table.columns);
  const prompt = `You are documenting an airline business simulation database. Generate a conservative, evidence-grounded business data dictionary entry for exactly this one PostgreSQL table.

RULES:
- Use only supplied schema, comments, foreign keys, constraints and repository evidence.
- Do not infer business meaning solely from a column name when evidence is insufficient.
- For unsupported meaning, set description to "Meaning not established from available evidence." and confidence to "unknown".
- Distinguish technical type from business meaning. Never invent units, calculations, ownership or lifecycle.
- If a column appears to be an identifier, say what it identifies only when evidence supports it.
- Keep descriptions concise, specific and useful to an implementation agent.
- Cite evidence as exact repository path and line number when present (e.g. supabase/functions/foo/index.ts:42); database comments may use reference "PostgreSQL COMMENT".
- Table domain must be one of: revenue_management, commercial, operations, fleet, finance, world_simulation, player_and_airline, reference_data, security_and_access, studio_internal, other, unknown.
- status is always "draft"; confidence is "high", "medium", "low" or "unknown".
- Return valid JSON only, matching: {"name":"...", "domain":"...", "description":"...", "purpose":"...", "status":"draft", "confidence":"...", "source_evidence":[{"reference":"...","supports":"..."}], "relationships":[{"column":"...", "referenced_table":"...", "referenced_column":"...", "business_meaning":"...", "confidence":"high|medium|low|unknown", "source_evidence":[{"reference":"...","supports":"..."}]}], "columns":[{"name":"...", "description":"...", "semantic_role":"...", "units":null, "origin":"unknown|user_input|game_generated|derived|reference_data|system_managed", "confidence":"high|medium|low|unknown", "status":"draft", "source_evidence":[{"reference":"...","supports":"..."}]}]}.
- Include EVERY supplied column exactly once, preserving names. No extra columns.

TABLE INPUT:
${JSON.stringify(table)}

REPOSITORY EVIDENCE:
${evidence}`;

  for (let attempt = 0; attempt < 4; attempt++) {
    const response = await fetch('https://openrouter.ai/api/v1/chat/completions', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + apiKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({ model, messages: [{ role: 'user', content: prompt }], temperature: 0, max_tokens: 7000, response_format: { type: 'json_object' }, usage: { include: true } }),
      signal: AbortSignal.timeout(120000)
    });
    const data = await response.json();
    if (!response.ok) {
      if (attempt < 3 && (response.status === 429 || response.status >= 500)) { await sleep(3000 * (attempt + 1)); continue; }
      throw new Error('OpenRouter dictionary generation failed: ' + (data.error?.message || response.status));
    }
    const content = data.choices?.[0]?.message?.content;
    if (!content) throw new Error('OpenRouter returned an empty dictionary response for ' + table.name);
    let parsed;
    try { parsed = JSON.parse(content); } catch { if (attempt < 3) continue; throw new Error('Invalid JSON for ' + table.name); }
    const expected = new Set(table.columns.map(c => c.name));
    const returned = new Set((parsed.columns || []).map(c => c.name));
    if (parsed.name !== table.name || (parsed.columns || []).length !== expected.size || expected.size !== returned.size || [...expected].some(name => !returned.has(name))) {
      if (attempt < 3) continue;
      throw new Error('Column coverage mismatch for ' + table.name + '; refusing partial dictionary output.');
    }
    const allowedReferences = new Set(evidence.split('\n').map(line => {
      const match = /^([^:]+:\d+):/.exec(line);
      return match?.[1] || null;
    }).filter(Boolean));
    const hasTableComment = Boolean(table.comment);
    const cleanEvidence = (items, hasComment = false) => (Array.isArray(items) ? items : []).filter(item =>
      item && (allowedReferences.has(String(item.reference || '')) || (hasComment && item.reference === 'PostgreSQL COMMENT'))
    );
    parsed.status = 'draft';
    if (!['revenue_management','commercial','operations','fleet','finance','world_simulation','player_and_airline','reference_data','security_and_access','studio_internal','other','unknown'].includes(parsed.domain)) parsed.domain = 'unknown';
    if (!['high','medium','low','unknown'].includes(parsed.confidence)) parsed.confidence = 'unknown';
    parsed.source_evidence = cleanEvidence(parsed.source_evidence, hasTableComment);
    if (hasTableComment && !parsed.source_evidence.some(item => item.reference === 'PostgreSQL COMMENT')) parsed.source_evidence.push({ reference: 'PostgreSQL COMMENT', supports: table.comment });
    parsed.relation_type = table.table_type;
    parsed.database_comment = table.comment || null;
    if (!parsed.source_evidence.length && !hasTableComment) {
      parsed.confidence = 'unknown';
      parsed.description = 'Meaning not established from available evidence.';
      parsed.purpose = 'Purpose not established from available evidence.';
    }
    parsed.columns = parsed.columns.map(column => {
      const sourceColumn = table.columns.find(item => item.name === column.name);
      const refs = cleanEvidence(column.source_evidence, Boolean(sourceColumn?.comment));
      if (sourceColumn?.comment && !refs.some(item => item.reference === 'PostgreSQL COMMENT')) refs.push({ reference: 'PostgreSQL COMMENT', supports: sourceColumn.comment });
      return {
        ...column,
        status: 'draft',
        confidence: ['high','medium','low','unknown'].includes(column.confidence) ? column.confidence : 'unknown',
        origin: ['unknown','user_input','game_generated','derived','reference_data','system_managed'].includes(column.origin) ? column.origin : 'unknown',
        sql_type: sourceColumn?.data_type || null,
        postgres_type: sourceColumn?.udt_name || null,
        nullable: sourceColumn?.is_nullable === 'YES',
        default: sourceColumn?.column_default || null,
        is_primary_key: sourceColumn?.is_primary_key || false,
        source_evidence: refs,
        ...(refs.length || sourceColumn?.comment ? {} : {
          confidence: 'unknown',
          description: 'Meaning not established from available evidence.',
          semantic_role: 'Unknown'
        })
      };
    });
    parsed.relationships = table.foreign_keys.map(edge => {
      const match = (parsed.relationships || []).find(item =>
        item.column === edge.column_name && item.referenced_table === edge.referenced_table && item.referenced_column === edge.referenced_column
      );
      const refs = cleanEvidence(match?.source_evidence, false);
      return {
        column: edge.column_name,
        referenced_table: edge.referenced_table,
        referenced_column: edge.referenced_column,
        business_meaning: refs.length ? String(match.business_meaning || 'Business meaning not established.') : 'Business meaning not established from available evidence.',
        confidence: refs.length ? (match.confidence || 'low') : 'unknown',
        status: 'draft',
        source_evidence: refs
      };
    });
    return parsed;
  }
}

try {
  const client = await pool.connect();
  let tables;
  try {
    const result = await client.query(`
      SELECT t.table_name AS name, t.table_type,
             obj_description((quote_ident(t.table_schema)||'.'||quote_ident(t.table_name))::regclass, 'pg_class') AS comment
      FROM information_schema.tables t
      WHERE t.table_schema = 'public' AND t.table_type IN ('BASE TABLE','VIEW','FOREIGN')
      ORDER BY t.table_name
    `);
    tables = result.rows;
    for (const table of tables) {
      const cols = await client.query(`
        SELECT c.column_name AS name, c.data_type, c.udt_name, c.is_nullable, c.column_default,
               EXISTS (SELECT 1 FROM information_schema.table_constraints tc JOIN information_schema.key_column_usage kcu ON tc.constraint_name=kcu.constraint_name AND tc.table_schema=kcu.table_schema WHERE tc.table_schema=c.table_schema AND tc.table_name=c.table_name AND tc.constraint_type='PRIMARY KEY' AND kcu.column_name=c.column_name) AS is_primary_key,
               col_description((quote_ident(c.table_schema)||'.'||quote_ident(c.table_name))::regclass,
                 (SELECT a.attnum FROM pg_attribute a WHERE a.attrelid=(quote_ident(c.table_schema)||'.'||quote_ident(c.table_name))::regclass AND a.attname=c.column_name)) AS comment
        FROM information_schema.columns c
        WHERE c.table_schema='public' AND c.table_name=$1 ORDER BY c.ordinal_position
      `, [table.name]);
      const fks = await client.query(`
        SELECT kcu.column_name, ccu.table_name AS referenced_table, ccu.column_name AS referenced_column
        FROM information_schema.table_constraints tc
        JOIN information_schema.key_column_usage kcu ON tc.constraint_name=kcu.constraint_name AND tc.table_schema=kcu.table_schema
        JOIN information_schema.constraint_column_usage ccu ON ccu.constraint_name=tc.constraint_name AND ccu.table_schema=tc.table_schema
        WHERE tc.table_schema='public' AND tc.table_name=$1 AND tc.constraint_type='FOREIGN KEY'
      `, [table.name]);
      table.columns = cols.rows;
      table.foreign_keys = fks.rows;
    }
  } finally { client.release(); }

  const dictionary = [];
  for (let index = 0; index < tables.length; index++) {
    const table = tables[index];
    console.log('Generating ' + (index + 1) + '/' + tables.length + ': ' + table.name);
    const entry = await describe(table);
    dictionary.push(entry);
    await sleep(900);
  }

  const output = {
    version: 1,
    generated_at: new Date().toISOString(),
    generator: { model, method: 'OpenRouter with live PostgreSQL schema, comments, constraints, foreign keys and repository source evidence', review_policy: 'All generated entries are drafts; approve only after human review.' },
    source: { database_schema: 'public', table_count: tables.length, column_count: tables.reduce((n,t)=>n+t.columns.length,0), repository_commit: execFileSync('git',['rev-parse','HEAD'],{encoding:'utf8'}).trim() },
    tables: dictionary
  };
  await mkdir('studio/data', { recursive: true });
  await writeFile('studio/data/data-dictionary.json', JSON.stringify(output, null, 2) + '\n');
  console.log('Wrote studio/data/data-dictionary.json: ' + tables.length + ' tables, ' + output.source.column_count + ' columns.');
} finally {
  await pool.end();
}
