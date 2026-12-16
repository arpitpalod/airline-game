import { createClient } from '@supabase/supabase-js';

export const SUPABASE_URL = import.meta.env.VITE_SUPABASE_URL as string;
export const INVITE_KEY = 'airline-game-invite';
export const SUPABASE_KEY = import.meta.env.VITE_SUPABASE_ANON_KEY as string;

export const supabase = createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: 'airline-game-auth' },
});

// Everything that goes wrong in the app is reported to the server's log (public.log_event, migration 0051; admins read
// it), so a player's problem can be traced later. Never throws and never waits: a lost report must not get in the way.
type EventKind = 'refused' | 'failed' | 'crash';
export function logEvent(kind: EventKind, fn: string | null, args: Record<string, unknown> | null, message: string,
                         detail: Record<string, unknown> = {}) {
  try {
    supabase.rpc('log_event', {
      p_kind: kind, p_fn: fn, p_args: args, p_message: String(message).slice(0, 1000),
      p_detail: { page: location.hash.slice(0, 200), build: __BUILD__, ...detail },
    }).then(() => undefined, () => undefined);
  } catch { /* the report is lost, never the player's work */ }
}

type DbError = { message: string; code?: string; details?: string | null; hint?: string | null };

// Reads: throw on error so React Query shows it.
export async function rows<T>(q: PromiseLike<{ data: unknown; error: DbError | null }>): Promise<T[]> {
  const t0 = Date.now();
  const { data, error } = await q;
  if (error) {
    const url = (q as unknown as { url?: URL }).url;
    logEvent('failed', `read ${url?.pathname.split('/').pop() ?? ''}`.trim(), null, error.message,
             { code: error.code, details: error.details, query: url?.search.slice(0, 500), ms: Date.now() - t0 });
    throw new Error(error.message);
  }
  return (data ?? []) as T[];
}

// Player actions are server functions; their error text is written for players. A refusal (the server's own message,
// SQL state P0001) and any other failure are both reported, with the arguments.
export async function call<T = unknown>(fn: string, args: Record<string, unknown>): Promise<T> {
  const t0 = Date.now();
  const { data, error } = await supabase.rpc(fn, args);
  if (error) {
    logEvent(error.code === 'P0001' ? 'refused' : 'failed', fn, args, error.message,
             { code: error.code, details: error.details, hint: error.hint, ms: Date.now() - t0 });
    throw new Error(cleanError(error.message));
  }
  return data as T;
}

function cleanError(m: string) {
  if (/JWT|token/i.test(m)) return 'Your sign-in has expired. Sign in again.';
  if (/Failed to fetch|NetworkError|Load failed/i.test(m)) return 'Could not reach the game server. Check your connection.';
  return m;
}

// Joining checks the invite code with the join function first; the account is then made by Supabase Auth's sign-up,
// which emails a 6-digit code to confirm the address (spec 14.21).
export async function checkInvite(invite: string) {
  let res: Response;
  try {
    res = await fetch(`${SUPABASE_URL}/functions/v1/join`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', apikey: SUPABASE_KEY },
      body: JSON.stringify({ invite }),
    });
  } catch {
    throw new Error('Could not reach the game server. Check your connection.');
  }
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error || 'Could not check the invite code');
}

// The Claude consultant (spec 14.25): the consultant edge function charges the fee and starts the report, then answers
// at once; the report is written in the background and read from consultant_reports.
// band (0079): which models write it; game admins only, to compare them (the database refuses anyone else).
export async function askConsultant(airline: string, band?: string): Promise<string> {
  const body = await consultantFn({ airline_id: airline, ...(band ? { band } : {}) }, airline);
  return body.report_id as string;
}

// The budget band, built from OpenRouter's model and benchmark lists by the game's rule (0079; game admins).
export interface BandBuilt { built: boolean; why?: string; candidates?: number; models_listed?: number; band?: { model: string; free: boolean; score: number }[] }
export const buildBudgetBand = () => consultantFn({ action: 'build_band' }, null) as unknown as Promise<BandBuilt>;

// The consultant exam (0083; game admins; the world must be paused): every firm writes a report on the same airlines,
// then the game runs each airline forward with and without the advice. The edge function starts the reports.
export const startExam = (world: string) =>
  consultantFn({ action: 'exam', world_id: world }, null) as unknown as Promise<{ exam_id: string; firms: string[]; airlines: number }>;

async function consultantFn(payload: Record<string, unknown>, airline: string | null): Promise<Record<string, unknown>> {
  const { data } = await supabase.auth.getSession();
  if (!data.session) throw new Error('Your sign-in has expired. Sign in again.');
  let res: Response;
  try {
    res = await fetch(`${SUPABASE_URL}/functions/v1/consultant`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', apikey: SUPABASE_KEY, authorization: `Bearer ${data.session.access_token}` },
      body: JSON.stringify(payload),
    });
  } catch (e) {
    logEvent('failed', 'consultant', { p_airline: airline }, String((e as Error).message));
    throw new Error('Could not reach the game server. Check your connection.');
  }
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const m = body.error || body.message || body.msg || 'The consultant could not start';
    logEvent(res.status === 400 || res.status === 403 ? 'refused' : 'failed', 'consultant', { p_airline: airline, action: payload.action ?? null }, m, { status: res.status });
    throw new Error(cleanError(m));
  }
  return body;
}
