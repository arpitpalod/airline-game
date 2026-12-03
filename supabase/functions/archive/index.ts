// Old week-by-week detail moves to files (spec 14.43, migration 0055). Called once an hour by the scheduler
// (game.history_call) with an empty body; it takes nothing from the caller and answers with counts only.
//  1. history_next: the oldest flight weeks whose rows are past their time in the database (history_keep_weeks).
//  2. history_take: one world's rows for one flight week, as text.
//  3. The text is compressed and stored in the private bucket 'history' as <world id>/week_<flight week>.csv.gz.
//  4. The stored file is looked up and its size compared: only a file that arrived whole counts.
//  5. history_done: the database removes exactly those rows and records the file. Any failure before this leaves every
//     row where it was, and the next call starts again from step 1.
// Deployed with verify_jwt off: the scheduler has no sign-in. That is safe because a call carries no input, moves only
// what the database itself says is ready, and returns no data. SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided
// by the platform and are never returned or logged.
import { createClient } from 'npm:@supabase/supabase-js@2';

const BUCKET = 'history';
const BUDGET_MS = 100_000;   // the function stops at 150 seconds on the Free plan: start no new file after 100

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

async function gzip(text: string): Promise<Uint8Array> {
  const stream = new Blob([text]).stream().pipeThrough(new CompressionStream('gzip'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return reply(405, { error: 'POST only' });
  const url = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) return reply(500, { error: 'Not set up' });
  const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const t0 = Date.now();
  let files = 0, rows = 0, bytes = 0;
  try {
    const next = await db.rpc('history_next', {});
    if (next.error) throw new Error(`history_next: ${next.error.message}`);
    for (const n of (next.data ?? []) as { world: string; week: number; rows: number }[]) {
      if (Date.now() - t0 > BUDGET_MS) break;
      const take = await db.rpc('history_take', { p_world: n.world, p_week: n.week });
      if (take.error) throw new Error(`history_take: ${take.error.message}`);
      const t = take.data as { rows: number; csv: string | null };
      if (!t?.csv || !(t.rows > 0)) continue;
      const gz = await gzip(t.csv);
      const name = `week_${String(n.week).padStart(5, '0')}.csv.gz`;
      const path = `${n.world}/${name}`;
      let up = await db.storage.from(BUCKET).upload(path, gz, { contentType: 'application/gzip', upsert: true });
      if (up.error && /not found/i.test(up.error.message)) {   // the first file ever: make the bucket, private
        const made = await db.storage.createBucket(BUCKET, { public: false });
        if (made.error && !/exist/i.test(made.error.message)) throw new Error(`bucket: ${made.error.message}`);
        up = await db.storage.from(BUCKET).upload(path, gz, { contentType: 'application/gzip', upsert: true });
      }
      if (up.error) throw new Error(`upload: ${up.error.message}`);
      // only a file that is there, whole, lets rows go
      const ls = await db.storage.from(BUCKET).list(n.world, { search: name, limit: 10 });
      if (ls.error) throw new Error(`list: ${ls.error.message}`);
      const f = (ls.data ?? []).find((x) => x.name === name);
      if (!f || Number((f.metadata as { size?: number } | null)?.size) !== gz.byteLength) throw new Error(`The file for week ${n.week} did not arrive whole`);
      const done = await db.rpc('history_done', { p_world: n.world, p_week: n.week, p_rows: t.rows, p_bytes: gz.byteLength, p_path: path });
      if (done.error) throw new Error(`history_done: ${done.error.message}`);
      files += 1; rows += t.rows; bytes += gz.byteLength;
    }
    return reply(200, { files, rows, bytes, ms: Date.now() - t0 });
  } catch (e) {
    console.error('archive failed:', e instanceof Error ? e.message : String(e));
    return reply(500, { error: 'The move stopped; nothing was removed that is not in a file', files, rows, bytes });
  }
});
