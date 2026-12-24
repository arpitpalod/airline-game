// Prints the current definition (pg_get_functiondef) of each named function after all migrations, as one JSON object,
// for tools/fnpatch.py. Usage: node fndef.mjs ../../supabase/migrations game.sell_week public.route_study ...
import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';
const [dir, ...names] = process.argv.slice(2);
const db = new PGlite();
await db.exec(`
  create role anon; create role authenticated; create role service_role;
  create role studio_reader; -- made by hand on the live database; 0084 grants to it
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$
    select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;
  grant usage on schema auth to authenticated, anon;
`);
for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.sql')).sort()) await db.exec(fs.readFileSync(`${dir}/${f}`, 'utf8'));
const out = {};
for (const n of names) {
  const [s, f] = n.split('.');
  const r = await db.query(`select pg_get_functiondef(p.oid) d from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = $1 and p.proname = $2 order by p.oid`, [s, f]);
  if (r.rows.length !== 1) { console.error(`${n}: ${r.rows.length} definitions`); process.exit(1); }
  out[n] = r.rows[0].d;
}
fs.writeSync(1, JSON.stringify(out));   // synchronous: process.exit would cut a large write short
process.exit(0);
