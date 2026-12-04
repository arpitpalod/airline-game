// The Admin screen's Autopilot card (migration 0057, spec 14.45): one value, autopilot's skill. It is the share of what
// a market short of seats could earn that autopilot reaches about three months after a route starts. At the top value
// or above autopilot knows every market as the game does (how 0057 arrives: switched off).
import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { num } from '../../lib/format';
import { useToast } from '../../components/toast';
import { Button, Field } from '../../components/ui';

export function AutopilotAdmin() {
  const { ref } = useGame();
  const toast = useToast();
  const qc = useQueryClient();
  const [v, setV] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const now = ref.param.autopilot_skill;
  if (now == null) return null;
  const top = ref.param.ap_skill_top ?? 1;
  const n = v == null ? null : Number(v);
  const bad = n == null || !Number.isFinite(n) || n < 50 || n > 100;
  return (
    <div className="card stack">
      <div className="card-title"><h2>Autopilot</h2><span className="small muted">all worlds</span></div>
      <div className="row" style={{ alignItems: 'flex-end', gap: 12 }}>
        <Field label="Skill, % of what a market short of seats could earn">
          <input className="input num" inputMode="decimal" aria-label="Autopilot skill" value={v ?? num(now * 100, 0)} onChange={(e) => setV(e.target.value)} />
        </Field>
        <Button kind="secondary" disabled={bad || n === Math.round(now * 100)} busy={busy} onClick={async () => {
          setBusy(true);
          try {
            await call('admin_set_param', { p_key: 'autopilot_skill', p_num: n! / 100 });
            setV(null);
            await qc.invalidateQueries({ queryKey: ['ref'] });
            toast('Saved. It prices the next week of selling.');
          } catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(false); }
        }}>Save</Button>
      </div>
      <div className="tiny muted">Reached about three months after a route starts · {num(top * 100, 0)}% or more: it knows every market as the game does</div>
    </div>
  );
}
