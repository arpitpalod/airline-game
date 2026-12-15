// The Admin screen's card "Who writes the reports" (migration 0079, spec 25.7): the bands of models the consultant can
// run on (public.ai_band, game admins), which one the game uses (admin_set_band), and the budget band built again from
// OpenRouter's own model and benchmark lists by the game's rule (the consultant edge function, {action: 'build_band'}).
// A band's models are tried in order, each a fallback for the one before; each shows when it last answered or failed.
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { buildBudgetBand, call } from '../../lib/api';
import { num } from '../../lib/format';
import { useToast } from '../../components/toast';
import { Badge, Button } from '../../components/ui';

export interface BandModel { id: string; name: string; provider: string; free: boolean; usd_mtok_in: number; usd_mtok_out: number;
  score: number | null; score_of: string | null; rank: number; active: boolean; last_ok_at: string | null; last_fail_at: string | null;
  last_fail: string | null; fails: number }
export interface Band { key: string; name: string; note: string; max_turns: number; max_quotes: number; built_at: string | null;
  built_note: string | null; default: boolean; models: BandModel[] }

export const useBands = (on = true) =>
  useQuery({ queryKey: ['admin', 'ai_band'], queryFn: () => call<Band[]>('ai_band', {}), enabled: on, staleTime: 60_000 });

const when = (s: string) => new Date(s).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const price = (m: BandModel) => (m.free ? 'free' : `$${num(m.usd_mtok_in, 2)} / $${num(m.usd_mtok_out, 2)} a million`);

export function ModelsAdmin() {
  const bands = useBands();
  const toast = useToast();
  const qc = useQueryClient();
  const [busy, setBusy] = useState('');
  if (!bands.data) return null;
  const run = async (what: string, fn: () => Promise<void>) => {
    setBusy(what);
    try { await fn(); await qc.invalidateQueries({ queryKey: ['admin', 'ai_band'] }); }
    catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(''); }
  };
  return (
    <div className="card stack" data-admin="models">
      <div className="card-title"><h2>Who writes the reports</h2></div>
      {bands.data.map((b) => (
        <div key={b.key} className="stack" style={{ gap: 4 }} data-band={b.key}>
          <div className="row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
            <span><b>{b.name}</b><span className="tiny muted"> · {b.max_turns} turns · {b.max_quotes} quotes</span></span>
            {b.default ? <Badge tone="good">In use</Badge>
              : b.models.some((m) => m.active) && (
                <Button kind="secondary" busy={busy === b.key} onClick={() => run(b.key, async () => {
                  await call('admin_set_band', { p_band: b.key });
                  toast(`${b.name} now writes the reports`);
                })}>Use this</Button>
              )}
          </div>
          {b.models.length === 0 && <div className="tiny muted">No models yet</div>}
          {b.models.map((m) => (
            <div key={m.id} className="tiny row" style={{ justifyContent: 'space-between', gap: 8 }} data-band-model={m.id}>
              <span>{m.rank}. {m.name}{m.score != null ? ` · ${num(m.score, 1)}` : ''}</span>
              <span className="num">
                {price(m)}
                {m.last_fail_at && (!m.last_ok_at || m.last_fail_at > m.last_ok_at)
                  ? <span style={{ color: 'var(--bad)' }}> · failed {when(m.last_fail_at)}</span>
                  : m.last_ok_at ? ` · ok ${when(m.last_ok_at)}` : ''}
              </span>
            </div>
          ))}
          {b.key === 'budget' && (
            <>
              {b.built_note && <div className="tiny muted">{b.built_note}</div>}
              <Button kind="secondary" busy={busy === 'build'} onClick={() => run('build', async () => {
                const r = await buildBudgetBand();
                toast(r.built ? `Budget band: ${r.band?.length ?? 0} models from ${r.candidates} that qualify` : r.why ?? 'Not built', r.built ? undefined : 'error');
              })}>{b.models.length ? 'Build again from OpenRouter' : 'Build from OpenRouter'}</Button>
            </>
          )}
        </div>
      ))}
    </div>
  );
}
