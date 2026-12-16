// Selling across the whole airline (migrations 0052, 0058, 0067): fares on the price list or autopilot's, the way of
// selling, overbooking and Saver closing, with what a change would bring worked out by the engine before saving. Also the
// line chart the chair draws its booking curves with.
import { useState } from 'react';
import { call } from '../lib/api';
import { useAirlineRm, useGame, useRoutes, useStrategies } from '../lib/data';
import { inr, num, pct, whole } from '../lib/format';
import type { Overbook, RmOutcome, RmPreview, StrategyKey } from '../lib/types';
import { useAction } from './toast';
import { Button, Seg } from './ui';

export const OB_NAME: Record<Overbook, string> = { off: 'Off', careful: 'Careful', standard: 'Standard', aggressive: 'Aggressive' };
export const OB_BLURB: Record<Overbook, string> = {
  off: 'Sells only the seats in the cabin. Nobody is bumped, but every no-show flies as an empty seat.',
  careful: 'Sells a few seats beyond the cabin, well inside the no-shows expected. About 1 traveller in 10,000 bumped; some seats still fly empty.',
  standard: 'Sells most of the expected no-shows beyond the cabin. About 1 traveller in 1,000 bumped.',
  aggressive: 'Sells every expected no-show. Almost no seat flies empty for no-shows, but in a week when more turn up than usual, about 6 in 1,000 are bumped and paid.',
};
const OBS: Overbook[] = ['off', 'careful', 'standard', 'aggressive'];
const SAVER_NET = [0, 21, 14, 7, 3];   // 0058: across the network Saver may stay on sale to the last day
const SHORT: Record<StrategyKey, string> = { fill: 'Fill', balanced: 'Balanced', top: 'Top fares', follow: 'Follow' } as Record<StrategyKey, string>;

/** A line chart against weeks before departure (left: a year out, right: departure). One axis; series told apart by
 *  line style and named in the legend. */
export function CurveChart({ series, max, rules = [], label, fmt }: {
  series: { name: string; v: (number | null)[]; dash?: string; color?: string }[]; max: number;
  rules?: { v: number; name: string }[]; label: string; fmt: (v: number) => string;
}) {
  const W = 420, H = 150, L = 44, R = 8, T = 10, B = 22, N = 51;
  const top = Math.max(1, max) * 1.05;
  const x = (n: number) => L + ((N - n) / N) * (W - L - R);
  const y = (v: number) => T + (1 - v / top) * (H - T - B);
  const [tip, setTip] = useState<number | null>(null);
  const path = (v: (number | null)[]) => {
    let d = '', pen = false;
    for (let n = Math.min(N, v.length - 1); n >= 0; n--) {
      const a = v[n];
      if (a == null) { pen = false; continue; }
      d += `${pen ? 'L' : 'M'}${x(n).toFixed(1)},${y(a).toFixed(1)}`; pen = true;
    }
    return d;
  };
  return (
    <div className="stack" style={{ gap: 4 }}>
      <svg viewBox={`0 0 ${W} ${H}`} width="100%" role="img" aria-label={label}
        onPointerMove={(e) => { const r = (e.currentTarget as SVGSVGElement).getBoundingClientRect(); const px = ((e.clientX - r.left) / r.width) * W;
          setTip(Math.max(0, Math.min(N, Math.round(N - ((px - L) / (W - L - R)) * N)))); }}
        onPointerLeave={() => setTip(null)}>
        {[0, 0.5, 1].map((f) => (
          <g key={f}><line x1={L} x2={W - R} y1={y(top * f / 1.05)} y2={y(top * f / 1.05)} stroke="var(--line)" />
            <text x={L - 6} y={y(top * f / 1.05) + 4} textAnchor="end" fontSize="10" fill="var(--muted)">{fmt(top * f / 1.05)}</text></g>
        ))}
        {rules.map((r) => (
          <g key={r.name}><line x1={L} x2={W - R} y1={y(r.v)} y2={y(r.v)} stroke="var(--line-strong)" strokeDasharray="2 3" />
            <text x={W - R - 2} y={y(r.v) - 3} textAnchor="end" fontSize="10" fill="var(--muted)">{r.name}</text></g>
        ))}
        {series.map((s) => <path key={s.name} d={path(s.v)} fill="none" stroke={s.color ?? 'var(--accent)'} strokeWidth="2" strokeDasharray={s.dash} strokeLinejoin="round" />)}
        {tip != null && <line x1={x(tip)} x2={x(tip)} y1={T} y2={H - B} stroke="var(--line-strong)" />}
        <text x={L} y={H - 6} fontSize="10" fill="var(--muted)">a year out</text>
        <text x={(L + W - R) / 2} y={H - 6} textAnchor="middle" fontSize="10" fill="var(--muted)">26 weeks</text>
        <text x={W - R} y={H - 6} textAnchor="end" fontSize="10" fill="var(--muted)">departure</text>
      </svg>
      <div className="legend">
        {series.map((s) => (
          <span key={s.name}><svg width="18" height="8" aria-hidden><line x1="0" x2="18" y1="4" y2="4" stroke={s.color ?? 'var(--accent)'} strokeWidth="2" strokeDasharray={s.dash} /></svg> {s.name}
            {tip != null && s.v[tip] != null ? `: ${fmt(s.v[tip]!)}` : ''}</span>
        ))}
        {tip != null && <span>{tip === 0 ? 'departure week' : `${tip} ${tip === 1 ? 'week' : 'weeks'} before`}</span>}
      </div>
    </div>
  );
}

/** Outcomes side by side: travellers and seats each way, money both ways; the first column is the base. */
export function PreviewTable({ rows, names }: { rows: RmOutcome[]; names: string[] }) {
  const base = rows[0];
  const line = (label: string, f: (o: RmOutcome) => string, v: (o: RmOutcome) => number, better: 1 | -1 | 0) => (
    <tr>
      <td>{label}</td>
      {rows.map((o, i) => {
        const dv = v(o) - v(base);
        const tone = i === 0 || better === 0 || Math.abs(dv) < 1e-9 ? '' : dv * better > 0 ? 'good' : 'bad-ink';
        return <td key={i} className={`r num ${tone}`}>{f(o)}</td>;
      })}
    </tr>
  );
  return (
    <table className="table expect">
      <thead><tr><th />{names.map((n) => <th key={n} className="r">{n}</th>)}</tr></thead>
      <tbody>
        {line('Sold, each way', (o) => num(o.sold), (o) => o.sold, 0)}
        {line('Load', (o) => pct(o.load), (o) => o.load, 0)}
        {line('Average fare', (o) => inr(o.avg_fare), (o) => o.avg_fare ?? 0, 0)}
        {line('Turned away (spill)', (o) => num(o.spill), (o) => o.spill, -1)}
        {line('Flew empty (spoil)', (o) => num(o.spoil), (o) => o.spoil, -1)}
        {line('Bumped', (o) => whole(o.bumped), (o) => o.bumped, -1)}
        {line('Takings, both ways', (o) => inr(o.revenue), (o) => o.revenue, 1)}
        {line('Compensation', (o) => inr(o.compensation), (o) => o.compensation, -1)}
        {line('Net', (o) => inr(o.net), (o) => o.net, 1)}
      </tbody>
    </table>
  );
}

/** The network's RM levers: how every route sells, overbooking and Saver closing, with what a change brings across the
 *  next 4 flight weeks of every route. */
export function NetworkRm() {
  const { airline } = useGame();
  const net = useAirlineRm();
  const routes = useRoutes();
  const strategies = useStrategies();
  const { run, busy } = useAction();
  const now = { policy: net.data?.policy ?? 'balanced', overbook: net.data?.overbook ?? 'standard', saver_days: net.data?.saver_days ?? 7 };
  const [pick, setPick] = useState<Partial<typeof now>>({});
  const [pv, setPv] = useState<RmPreview | null>(null);
  const pricing = net.data?.pricing ?? 'autopilot';   // 0058: the price list (one fare a route for the whole sale) or autopilot
  const d = { ...now, ...pick };
  const changed = (Object.keys(pick) as (keyof typeof now)[]).filter((k) => pick[k] !== now[k]);
  const n = (routes.data?.routes ?? []).length;
  if (n === 0) return null;
  const set = (k: keyof typeof now, v: string | number) => { setPick((o) => ({ ...o, [k]: v })); setPv(null); };
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Selling across the network</h2><span className="small muted">{n} {n === 1 ? 'route' : 'routes'}</span></div>
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">Fares</div>
        <Seg block value={pricing} onChange={(v) => { if (v !== pricing) run('npr', () => call('set_pricing', { p_airline: airline.id, p_pricing: v }), 'Saved. It counts from the next week of selling.'); }}
          options={[{ value: 'list', label: 'Price list' }, { value: 'autopilot', label: 'Autopilot' }]} />
      </div>
      {pricing === 'autopilot' && <div className="stack" style={{ gap: 4 }}>
        <div className="small">How every route sells</div>
        <Seg block value={d.policy} onChange={(v) => set('policy', v)} options={(strategies.data ?? []).map((s) => ({ value: s.key, label: SHORT[s.key] ?? s.name }))} />
      </div>}
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">Overbooking</div>
        <Seg block value={d.overbook} onChange={(v) => set('overbook', v)} options={OBS.map((o) => ({ value: o, label: OB_NAME[o] }))} />
        <div className="tiny muted">{OB_BLURB[d.overbook as Overbook]} The engine overbooks only where travellers do not show: more on business routes, less on leisure ones.</div>
      </div>
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">Saver closes before departure</div>
        <Seg block value={String(d.saver_days)} onChange={(v) => set('saver_days', Number(v))} options={SAVER_NET.map((x) => ({ value: String(x), label: x === 0 ? 'Never' : `${x} days` }))} />
      </div>
      <p className="tiny muted" style={{ margin: 0 }}><b>Spill</b> is travellers turned away because seats ran out at a low fare: money left on the table. <b>Spoil</b> is seats that fly empty. Selling cheaper and overbooking cut spoil but raise spill and bumping; holding fares up does the reverse. The best week has a little of both.</p>
      {pv && <PreviewTable rows={pv.options} names={['As now', 'With changes']} />}
      <div className="row" style={{ gap: 8 }}>
        <Button kind="secondary" disabled={changed.length === 0} busy={busy === 'npv'} onClick={() => run('npv', async () => setPv(await call<RmPreview>('rm_preview', {
          p_airline: airline.id, p_route: null, p_week: null, p_options: [{}, Object.fromEntries(changed.map((k) => [k, d[k]]))] })))}>What it brings</Button>
        <Button disabled={changed.length === 0} busy={busy === 'nrm'} onClick={() => run('nrm', () => call('set_rm_network', {
          p_airline: airline.id, p_policy: pick.policy ?? null, p_overbook: pick.overbook ?? null, p_saver_days: pick.saver_days ?? null }),
          'Saved. It counts from the next week of selling.').then(() => { setPick({}); setPv(null); })}>Save</Button>
      </div>
      <p className="tiny muted" style={{ margin: 0 }}>What it brings: the next 4 flight weeks of every route, sold forward under each choice.</p>
    </div>
  );
}
