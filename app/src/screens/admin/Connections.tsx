// The Admin screen's Connections card (migration 0073, spec 14.61): the three game values a connection is made and
// priced by, for all worlds. A connection may be so many times as long as flying direct; each flight takes off its part
// of the city pair's fare the share of its seats autopilot expects to fly empty, times the rate, at most the deepest cut.
import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { useToast } from '../../components/toast';
import { Button, Field } from '../../components/ui';

const VALUES: { k: string; label: string; pct?: boolean; min: number; max: number }[] = [
  { k: 'conn_calc_detour', label: 'Longest way round, times direct', min: 1, max: 3 },
  { k: 'conn_cut_max', label: 'Deepest cut on a flight, %', pct: true, min: 0, max: 100 },
  { k: 'conn_cut_rate', label: 'Cut per share of seats flying empty', min: 0, max: 5 },
];

export function ConnectionsAdmin() {
  const { ref } = useGame();
  const toast = useToast();
  const qc = useQueryClient();
  const [v, setV] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  if (ref.param.conn_cut_max == null) return null;
  const now = (p: (typeof VALUES)[number]) => (p.pct ? Math.round(ref.param[p.k] * 100) : ref.param[p.k]);
  const changed = VALUES.filter((p) => v[p.k] != null && Number(v[p.k]) !== now(p));
  const bad = VALUES.some((p) => v[p.k] != null && (v[p.k].trim() === '' || !Number.isFinite(Number(v[p.k])) || Number(v[p.k]) < p.min || Number(v[p.k]) > p.max));
  return (
    <div className="card stack" data-admin="connections">
      <div className="card-title"><h2>Connections</h2><span className="small muted">all worlds</span></div>
      <div className="grid3">
        {VALUES.map((p) => (
          <Field key={p.k} label={p.label}>
            <input className="input num" inputMode="decimal" aria-label={p.label} value={v[p.k] ?? String(now(p))} onChange={(e) => setV({ ...v, [p.k]: e.target.value })} />
          </Field>
        ))}
      </div>
      <Button kind="secondary" disabled={bad || !changed.length} busy={busy} onClick={async () => {
        setBusy(true);
        try {
          for (const p of changed) await call('admin_set_param', { p_key: p.k, p_num: p.pct ? Number(v[p.k]) / 100 : Number(v[p.k]) });
          setV({});
          await qc.invalidateQueries({ queryKey: ['ref'] });
          toast('Saved. It prices the next week of selling.');
        } catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(false); }
      }}>Save</Button>
      <div className="tiny muted">A flight expected to fly 30% empty gives connecting travellers 30% off its part at a rate of 1</div>
    </div>
  );
}
