// The Admin screen's card for the consultant's door (migration 0075, spec 14.63; stage 2 of spec section 25). An
// admin opens a door to the own airline: an address that Claude or any other MCP client reads the airline through
// (the edge function `door`) with the pass's key. The key is shown once; the database keeps only its hash.
// Read only for whoever holds it; ending a door closes it at once. For admins first: a door for every player needs
// its price in the game and its opposite before it is built.
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { call, rows, supabase } from '../../lib/api';
import { useGame } from '../../lib/data';
import { useToast } from '../../components/toast';
import { Button } from '../../components/ui';

interface Pass { id: string; label: string; made_at: string; ends_at: string; last_at: string | null; calls: number }
const day = (s: string) => new Date(s).toLocaleDateString(undefined, { day: 'numeric', month: 'short' });
const line = { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 } as const;

export function DoorAdmin() {
  const { airline, ref } = useGame();
  const toast = useToast();
  const qc = useQueryClient();
  const [busy, setBusy] = useState('');
  const [made, setMade] = useState<{ address: string; key: string } | null>(null);
  const passes = useQuery({ queryKey: ['door', airline.id],
    queryFn: () => rows<Pass>(supabase.from('consultant_passes').select('id,label,made_at,ends_at,last_at,calls').eq('airline_id', airline.id).is('ended_at', null).order('made_at')) });
  if (ref.param.door_pass_days == null) return null;
  const open = (passes.data ?? []).filter((p) => new Date(p.ends_at).getTime() > Date.now());
  const run = async (what: string, fn: () => Promise<void>) => {
    setBusy(what);
    try { await fn(); await qc.invalidateQueries({ queryKey: ['door', airline.id] }); }
    catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(''); }
  };
  return (
    <div className="card stack" data-admin="door">
      <div className="card-title"><h2>A consultant's door</h2><span className="small muted">{airline.code} · read only</span></div>
      <div className="tiny muted">An address for Claude · {ref.param.door_calls_day} look-ups and {ref.param.door_quotes_day} slow quotes a day · open {ref.param.door_pass_days} days</div>
      {made && (
        <div className="stack" style={{ gap: 4 }}>
          {([['Address', made.address, 'address'], ['Key', made.key, 'key']] as const).map(([label, value, k]) => (
            <div key={k} style={line}>
              <input className="input" readOnly aria-label={`The door's ${k}`} {...{ [`data-door-${k}`]: '' }} value={value} onFocus={(e) => e.target.select()} />
              <Button kind="secondary" onClick={async () => {
                try { await navigator.clipboard.writeText(value); toast(`${label} copied`); } catch { toast('Select it and copy', 'error'); }
              }}>Copy {label.toLowerCase()}</Button>
            </div>
          ))}
          <span className="tiny muted">The key is shown once · whoever holds it reads this airline</span>
        </div>
      )}
      {open.map((p) => (
        <div key={p.id} className="small" style={line} data-pass={p.id}>
          <span><b>{p.label}</b><span className="tiny muted"> · opened {day(p.made_at)} · until {day(p.ends_at)} · {p.calls} look-ups{p.last_at ? ` · last ${day(p.last_at)}` : ''}</span></span>
          <Button kind="secondary" busy={busy === p.id} onClick={() => run(p.id, async () => {
            await call('admin_pass_end', { p_pass: p.id });
            setMade(null);
            toast('Door closed');
          })}>End</Button>
        </div>
      ))}
      <Button kind="secondary" disabled={open.length >= ref.param.door_passes_max} busy={busy === 'open'} onClick={() => run('open', async () => {
        const r = await call<{ address: string; key: string }>('admin_pass_create', { p_airline: airline.id, p_label: null });
        setMade({ address: r.address, key: r.key });
        toast('Door open. Copy its key now.');
      })}>Open a door</Button>
    </div>
  );
}
