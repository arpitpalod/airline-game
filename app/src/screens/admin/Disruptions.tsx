// Admin: the world's disruptions (0025, 0028): Calm, Real, Rough and each event's odds, length and size.
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { call, rows, supabase } from '../../lib/api';
import { useGame, useWorldOptions } from '../../lib/data';
import { useToast } from '../../components/toast';
import { Badge, Button, Field, Seg } from '../../components/ui';

// Each event: how often (a chance a day; per aircraft for groundings), how big and how long. Values the admin has not set
// follow the game's defaults ("Real"). Players are not told.
type DKey = string;

const EVENTS: { id: string; name: string; what: string; prob: DKey; size?: { lo: DKey; hi: DKey; label: string; pct: 'over1' | 'share' };
  len: { lo: DKey; hi: DKey; unit: 'days' | 'weeks' } }[] = [
  { id: 'ground', name: 'Aircraft groundings', what: 'A technical fault grounds one aircraft; without a spare at its base, its flights are cancelled.',
    prob: 'ground_prob_day', len: { lo: 'ground_days_min', hi: 'ground_days_max', unit: 'days' } },
  { id: 'fuel', name: 'Fuel shocks', what: 'Jet fuel jumps for some weeks. Hedged fuel is protected.', prob: 'event_fuel_prob_day',
    size: { lo: 'event_fuel_mult_min', hi: 'event_fuel_mult_max', label: 'Fuel up by', pct: 'over1' }, len: { lo: 'event_fuel_days_min', hi: 'event_fuel_days_max', unit: 'weeks' } },
  { id: 'fx', name: 'Currency swings', what: 'The rupee weakens for some months: leases, maintenance and aircraft loans cost more.', prob: 'event_fx_prob_day',
    size: { lo: 'event_fx_mult_min', hi: 'event_fx_mult_max', label: 'Rupee weaker by', pct: 'over1' }, len: { lo: 'event_fx_days_min', hi: 'event_fx_days_max', unit: 'weeks' } },
  { id: 'engine', name: 'Engine events', what: 'Inspections ground part of one aircraft type across the world.', prob: 'event_engine_prob_day',
    size: { lo: 'event_engine_share_min', hi: 'event_engine_share_max', label: 'Share of the type', pct: 'share' }, len: { lo: 'event_engine_days_min', hi: 'event_engine_days_max', unit: 'weeks' } },
  // 0028
  { id: 'airport', name: 'Airport closures', what: 'An Indian airport closes (bigger ones more often): its flights are cancelled and travellers refunded. A big one can bring a fare cap.',
    prob: 'event_airport_prob_day', len: { lo: 'event_airport_days_min', hi: 'event_airport_days_max', unit: 'days' } },
  { id: 'airspace', name: 'Airspace closures', what: 'The airspace west of India closes: flights from north India to the west fly round it; aircraft that can no longer reach are cancelled.',
    prob: 'event_airspace_prob_day', len: { lo: 'event_airspace_days_min', hi: 'event_airspace_days_max', unit: 'weeks' } },
];

const MORE_KEYS = ['late_delivery_prob', 'late_delivery_max_weeks', 'fare_cap_on', 'fare_cap_mult', 'fare_cap_weeks'];

const OLD_PROBS = ['ground_prob_day', 'event_fuel_prob_day', 'event_fx_prob_day', 'event_engine_prob_day'];

const D_KEYS = [...EVENTS.flatMap((e) => [e.prob, e.len.lo, e.len.hi, ...(e.size ? [e.size.lo, e.size.hi] : [])]), ...MORE_KEYS];

const PER_YEAR = [0, 0.2, 0.5, 1, 2, 4, 6, 12];

const often = (y: number, perAircraft: boolean) => {
  const tail = perAircraft ? ' per aircraft' : '';
  if (y <= 0) return 'Never';
  if (y >= 11.5) return `About once a month${tail}`;
  if (y >= 1.5) return `About ${Math.round(y)} times a year${tail}`;
  if (y >= 0.9) return `About once a year${tail}`;
  return `About once in ${Math.round((1 / y) * 10) / 10} years${tail}`;
};

export function DisruptionsAdmin() {
  const { world, ref } = useGame();
  const options = useWorldOptions();
  const toast = useToast();
  const qc = useQueryClient();
  const own = useQuery({ queryKey: ['admin', world.id, 'world_params'],
    queryFn: () => rows<{ key: string; num: number }>(supabase.from('world_params').select('key,num').eq('world_id', world.id)) });
  const [draft, setDraft] = useState<Record<string, number> | null>(null);
  const [busy, setBusy] = useState(false);
  if (!own.data) return null;
  const def = (k: string) => Number(ref.param[k] ?? 0);
  const saved: Record<string, number> = Object.fromEntries(D_KEYS.map((k) => [k, Number(own.data!.find((r) => r.key === k)?.num ?? def(k))]));
  const v = draft ?? saved;
  const set = (k: string, x: number) => setDraft({ ...v, [k]: x });
  // Calm, Real and Rough are the founder's Shocks choices (world_options): old shocks by prob_mult, the newer ones by value
  const presetOf = (name: string): Record<string, number> => {
    const pv = options.data?.find((o) => o.setting === 'shocks' && o.option === name)?.vals ?? {};
    const m = Number(pv.prob_mult ?? 1);
    return Object.fromEntries(D_KEYS.map((k) => [k, k in pv ? Number(pv[k]) : OLD_PROBS.includes(k) ? Math.min(12 / 364, def(k) * m) : def(k)]));
  };
  const preset = (name: string) => setDraft(presetOf(name));
  const changed = D_KEYS.some((k) => Math.abs(v[k] - saved[k]) > 1e-9);
  const isPreset = (name: string) => { const p = presetOf(name); return D_KEYS.every((k) => Math.abs(v[k] - p[k]) < 1e-9); };
  const label = isPreset('real') ? 'Real' : isPreset('calm') ? 'Calm' : isPreset('rough') ? 'Rough' : 'Custom';
  const days = (k: string, unit: 'days' | 'weeks') => (unit === 'weeks' ? Math.round(v[k] / 7) : Math.round(v[k]));
  const fromUnit = (x: number, unit: 'days' | 'weeks') => (unit === 'weeks' ? x * 7 : x);
  const pctOf = (x: number, kind: 'over1' | 'share') => Math.round((kind === 'over1' ? x - 1 : x) * 100);
  const fromPct = (x: number, kind: 'over1' | 'share') => (kind === 'over1' ? 1 + x / 100 : x / 100);
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Disruptions</h2><span className="small muted">{world.name} only · players are not told</span></div>
      <div className="row wrap" role="group" aria-label="Disruption presets">
        <Button size="sm" kind="secondary" disabled={!options.data} onClick={() => preset('calm')}>Calm</Button>
        <Button size="sm" kind="secondary" disabled={!options.data} onClick={() => preset('real')}>Real</Button>
        <Button size="sm" kind="secondary" disabled={!options.data} onClick={() => preset('rough')}>Rough</Button>
        <Badge>{label}</Badge>
      </div>
      <p className="tiny muted">Real is close to Indian airlines today: about 1% of flights cancelled; a fuel shock, a currency swing and an engine event each about once in three years; an airport closure about twice a year; the airspace west of India closed about every 4 years; a quarter of new aircraft late. Calm and Rough are the founders' choices of the same names. At most once a month; one shock of each kind at a time.</p>
      {EVENTS.map((e) => {
        const y = v[e.prob] * 364;
        const opts = [...new Set([...PER_YEAR, Math.round(def(e.prob) * 364 * 1000) / 1000, Math.round(y * 1000) / 1000])].sort((a, b) => a - b);
        return (
          <div key={e.id} className="stack" style={{ gap: 6, borderTop: '1px solid var(--line)', paddingTop: 10 }}>
            <div className="strong">{e.name}</div>
            <div className="tiny muted">{e.what}</div>
            <Field label="How often">
              <select className="input" aria-label={`${e.name}: how often`} value={Math.round(y * 1000) / 1000}
                onChange={(ev) => set(e.prob, Number(ev.target.value) / 364)}>
                {opts.map((o) => <option key={o} value={o}>{often(o, e.id === 'ground')}{Math.abs(o - def(e.prob) * 364) < 0.001 ? ' · Real' : ''}</option>)}
              </select>
            </Field>
            <div className="grid2">
              {e.size && <Field label={`${e.size.label} (%)`}>
                <div className="row" style={{ gap: 6 }}>
                  <input className="input num" inputMode="numeric" aria-label={`${e.name}: lowest size`} value={pctOf(v[e.size.lo], e.size.pct)}
                    onChange={(ev) => set(e.size!.lo, fromPct(Number(ev.target.value), e.size!.pct))} />
                  <span className="small muted">to</span>
                  <input className="input num" inputMode="numeric" aria-label={`${e.name}: highest size`} value={pctOf(v[e.size.hi], e.size.pct)}
                    onChange={(ev) => set(e.size!.hi, fromPct(Number(ev.target.value), e.size!.pct))} />
                </div>
              </Field>}
              <Field label={`Lasts (${e.len.unit})`}>
                <div className="row" style={{ gap: 6 }}>
                  <input className="input num" inputMode="numeric" aria-label={`${e.name}: shortest`} value={days(e.len.lo, e.len.unit)}
                    onChange={(ev) => set(e.len.lo, fromUnit(Number(ev.target.value), e.len.unit))} />
                  <span className="small muted">to</span>
                  <input className="input num" inputMode="numeric" aria-label={`${e.name}: longest`} value={days(e.len.hi, e.len.unit)}
                    onChange={(ev) => set(e.len.hi, fromUnit(Number(ev.target.value), e.len.unit))} />
                </div>
              </Field>
            </div>
          </div>
        );
      })}
      <div className="stack" style={{ gap: 6, borderTop: '1px solid var(--line)', paddingTop: 10 }}>
        <div className="strong">Late aircraft deliveries</div>
        <div className="tiny muted">13 weeks before a new aircraft from the maker is due, it may be put back.</div>
        <div className="grid2">
          <Field label="New aircraft late (%)">
            <input className="input num" inputMode="numeric" aria-label="Late deliveries: share late" value={Math.round(v.late_delivery_prob * 100)}
              onChange={(ev) => set('late_delivery_prob', Math.max(0, Math.min(100, Number(ev.target.value))) / 100)} />
          </Field>
          <Field label="Up to (weeks)">
            <input className="input num" inputMode="numeric" aria-label="Late deliveries: up to weeks" value={Math.round(v.late_delivery_max_weeks)}
              onChange={(ev) => set('late_delivery_max_weeks', Number(ev.target.value))} />
          </Field>
        </div>
      </div>
      <div className="stack" style={{ gap: 6, borderTop: '1px solid var(--line)', paddingTop: 10 }}>
        <div className="strong">Fare caps in a crisis</div>
        <div className="tiny muted">After a big airport closes, economy fares on domestic routes to and from it are capped.</div>
        <Seg value={v.fare_cap_on >= 1 ? 'on' : 'off'} options={[{ value: 'on', label: 'On' }, { value: 'off', label: 'Off' }]}
          onChange={(x) => set('fare_cap_on', x === 'on' ? 1 : 0)} />
        <div className="grid2">
          <Field label="Cap (times the reference fare)">
            <input className="input num" inputMode="decimal" aria-label="Fare caps: multiple" value={v.fare_cap_mult}
              onChange={(ev) => set('fare_cap_mult', Number(ev.target.value))} />
          </Field>
          <Field label="Lasts (weeks)">
            <input className="input num" inputMode="numeric" aria-label="Fare caps: weeks" value={Math.round(v.fare_cap_weeks)}
              onChange={(ev) => set('fare_cap_weeks', Number(ev.target.value))} />
          </Field>
        </div>
      </div>
      <div className="row wrap">
        <Button disabled={!changed} busy={busy} onClick={async () => {
          setBusy(true);
          try {
            // values equal to the game's default are cleared, so the world follows the default if it changes
            await call('admin_set_disruptions', { p_world: world.id,
              p_values: Object.fromEntries(D_KEYS.map((k) => [k, Math.abs(v[k] - def(k)) < 1e-9 ? null : v[k]])) });
            toast(`Disruptions saved for ${world.name}. They apply from the next game day.`);
            setDraft(null);
            await qc.invalidateQueries({ queryKey: ['admin', world.id, 'world_params'] });
          } catch (er) { toast((er as Error).message, 'error'); } finally { setBusy(false); }
        }}>Save disruptions</Button>
        {changed && <Button kind="secondary" onClick={() => setDraft(null)}>Undo</Button>}
      </div>
    </div>
  );
}
