// Revenue management, the second engine (migration 0052, spec 14.40). A year of flight weeks on sale, as a graph and as a
// calendar; tap a week for everything about it (its booking curve, fares and bid price, who is buying, the rivals' fares)
// and its levers, with what a change would bring worked out by the engine itself before saving.
import { useMemo, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { call } from '../lib/api';
import { useAirlineRm, useGame, useRmAlerts, useRmWeek, useRoutes, useRouteWeeks, useStrategies } from '../lib/data';
import { calDate, inr, num, pct, weekLabel, weekStart } from '../lib/format';
import type { Overbook, RmAlert, RmOutcome, RmPreview, RmWeek, Route, RouteWeek, StrategyKey } from '../lib/types';
import { useAction } from './toast';
import { Badge, Button, Loading, Seg, Sheet } from './ui';

export const OB_NAME: Record<Overbook, string> = { off: 'Off', careful: 'Careful', standard: 'Standard', aggressive: 'Aggressive' };
export const OB_BLURB: Record<Overbook, string> = {
  off: 'Sells only the seats in the cabin. Nobody is bumped, but every no-show flies as an empty seat.',
  careful: 'Sells a few seats beyond the cabin, well inside the no-shows expected. About 1 traveller in 10,000 bumped; some seats still fly empty.',
  standard: 'Sells most of the expected no-shows beyond the cabin. About 1 traveller in 1,000 bumped.',
  aggressive: 'Sells every expected no-show. Almost no seat flies empty for no-shows, but in a week when more turn up than usual, about 6 in 1,000 are bumped and paid.',
};
const OBS: Overbook[] = ['off', 'careful', 'standard', 'aggressive'];
const SAVER_DAYS = [21, 14, 7, 3];
const SHORT: Record<StrategyKey, string> = { fill: 'Fill', balanced: 'Balanced', top: 'Top fares', follow: 'Follow' } as Record<StrategyKey, string>;

const soldOf = (w: RouteWeek) => w.bk_be + w.bk_l + w.bk_u + w.bk_b;
const cabin = (w: RouteWeek) => w.seats_e + w.seats_b;
/** The first flight week the next selling prices: levers count from there. */
export const nextSellWeek = (gameDay: number) => Math.floor((gameDay + 6) / 7) + 1;

/** The year on sale: how full each flight week is and its open fare, as a graph or a calendar. */
export function RmWeeks({ route }: { route: Route }) {
  const { world } = useGame();
  const weeks = useRouteWeeks(route.id);
  const [view, setView] = useState<'graph' | 'calendar'>('graph');
  const [sp] = useSearchParams();
  const [open, setOpen] = useState<number | null>(sp.get('week') ? Number(sp.get('week')) : null);   // ?week=31 from an alert
  const alerts = useRmAlerts(route.id);
  const last = nextSellWeek(world.game_day) - 1;   // the last week of selling
  const on = useMemo(() => (weeks.data ?? []).filter((w) => w.flown_e == null && w.week >= last), [weeks.data, last]);
  if (weeks.isLoading) return <div className="card"><Loading h={140} /></div>;
  const firstWeek = Math.floor((route.first_flight_day - 1) / 7) + 1;
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Seats on sale</h2><span className="small muted">a year ahead</span></div>
      {on.length === 0 ? (
        <p className="small muted">Nothing on sale yet. Flights go on sale a year ahead once an aircraft is on the route{firstWeek > last ? `; the first flight is in week ${firstWeek}` : ''}.</p>
      ) : (
        <>
          <Seg block value={view} onChange={setView} options={[{ value: 'graph', label: 'Graph' }, { value: 'calendar', label: 'Calendar' }]} />
          {view === 'graph' ? <WeeksGraph on={on} onPick={setOpen} /> : <WeeksCalendar on={on} start={world.start_date} onPick={setOpen} />}
          <p className="tiny muted" style={{ margin: 0 }}>Tap a week to see how it is selling.</p>
          {(alerts.data ?? []).slice(0, 4).map((x) => (
            <button key={x.week} type="button" className="rm-alert" onClick={() => setOpen(x.week)}>
              <b>Week {x.week}</b> · {alertText(x)}
            </button>
          ))}
        </>
      )}
      {open != null && <WeekSheet route={route} week={open} onClose={() => setOpen(null)} />}
    </div>
  );
}

function WeeksGraph({ on, onPick }: { on: RouteWeek[]; onPick: (w: number) => void }) {
  const col = 14, W = on.length * col, H = 72, T = 8, B = 8;
  const fare = (w: RouteWeek) => (w.saver_open === false ? w.price_f : w.price_e) ?? null;
  const fs = on.map(fare).filter((x): x is number => x != null);
  const lo = Math.min(...fs), hi = Math.max(...fs, lo + 1);
  const y = (v: number) => T + (1 - (v - lo) / (hi - lo)) * (H - T - B);
  const pts = on.map((w, i) => ({ w, x: i * col + col / 2, f: fare(w) })).filter((p) => p.f != null) as { w: RouteWeek; x: number; f: number }[];
  const line = pts.map((p, i) => `${i ? 'L' : 'M'}${p.x.toFixed(1)},${y(p.f).toFixed(1)}`).join('');
  return (
    <div className="stack" style={{ gap: 4 }}>
      <div className="tiny muted">Share of seats sold, by flight week</div>
      <div className="hscroll">
        <div style={{ width: W }}>
          <div className="weeks-strip y52" style={{ gridTemplateColumns: `repeat(${on.length}, ${col - 2}px)` }} aria-label="Share of seats sold for each flight week">
            {on.map((w) => {
              const f = cabin(w) > 0 ? Math.min(1, soldOf(w) / cabin(w)) : 0;
              return (
                <button key={w.week} type="button" className={`wk${f >= 0.98 ? ' full' : ''}`} onClick={() => onPick(w.week)}
                  aria-label={`Week ${w.week}, ${pct(f)} sold`} title={`Week ${w.week}: ${pct(f)} sold`}>
                  <i style={{ height: `${Math.round(f * 100)}%` }} />
                </button>
              );
            })}
          </div>
          <div className="tiny muted" style={{ margin: '8px 0 2px' }}>Fare on sale now, by flight week · {inr(lo)} to {inr(hi)}</div>
          <svg viewBox={`0 0 ${W} ${H}`} width={W} height={H} role="img" aria-label={`Fares on sale from ${inr(lo)} to ${inr(hi)}`}>
            <line x1={0} x2={W} y1={H - B} y2={H - B} stroke="var(--line)" />
            <path d={line} fill="none" stroke="var(--accent)" strokeWidth="2" strokeLinejoin="round" />
            {pts.map((p) => (
              <g key={p.w.week} onClick={() => onPick(p.w.week)} style={{ cursor: 'pointer' }}>
                <circle cx={p.x} cy={y(p.f)} r={7} fill="transparent" />
                <circle cx={p.x} cy={y(p.f)} r={2.5} fill="var(--accent)"><title>Week {p.w.week}: {inr(p.f)}</title></circle>
              </g>
            ))}
          </svg>
          <div className="weeks-axis"><span>Week {on[0].week}</span><span>Week {on[on.length - 1].week}</span></div>
        </div>
      </div>
    </div>
  );
}

function WeeksCalendar({ on, start, onPick }: { on: RouteWeek[]; start: string; onPick: (w: number) => void }) {
  const months: { label: string; weeks: RouteWeek[] }[] = [];
  for (const w of on) {
    const c = calDate(weekStart(w.week), start);
    const label = `${c.m} ${c.y}`;
    if (months.length === 0 || months[months.length - 1].label !== label) months.push({ label, weeks: [] });
    months[months.length - 1].weeks.push(w);
  }
  return (
    <div className="rm-cal">
      {months.map((m) => (
        <div key={m.label} className="rm-month">
          <div className="tiny muted">{m.label}</div>
          <div className="rm-cells">
            {m.weeks.map((w) => {
              const f = cabin(w) > 0 ? soldOf(w) / cabin(w) : 0;
              const fare = (w.saver_open === false ? w.price_f : w.price_e) ?? null;
              return (
                <button key={w.week} type="button" className={`rm-cell${f >= 0.98 ? ' full' : ''}`} onClick={() => onPick(w.week)}
                  aria-label={`Week ${w.week}, ${pct(f)} sold, fare ${inr(fare)}`}>
                  <span className="tiny muted">Wk {w.week}</span>
                  <span className="small num"><b>{pct(Math.min(1, f))}</b></span>
                  <span className="tiny num">{inr(fare)}</span>
                  <i style={{ width: `${Math.round(Math.min(1, f) * 100)}%` }} />
                </button>
              );
            })}
          </div>
        </div>
      ))}
    </div>
  );
}

/** A line chart against weeks before departure (left: a year out, right: departure). One axis; series told apart by
 *  line style and named in the legend. */
function CurveChart({ series, max, rules = [], label, fmt }: {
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

/** Everything about one flight week (read-only: pricing decisions are the network's). */
export function WeekSheet({ route, week, onClose }: { route: Route; week: number; onClose: () => void }) {
  const { world } = useGame();
  const q = useRmWeek(route.id, week);
  const x: RmWeek | undefined = q.data;
  if (!x) return <Sheet title={weekLabel(week, world.start_date)} onClose={onClose}>{q.error ? <p className="small bad-ink">{(q.error as Error).message}</p> : <Loading h={240} />}</Sheet>;

  const lv = x.levers;
  const seats = x.seats_e + x.seats_b, sold = x.sold.economy + x.sold.business_cabin;
  const typical = x.curve.past_share.map((v) => (v == null ? null : v * seats));
  const weeksOut = x.weeks_out <= 0 ? 'flying this week' : `${x.weeks_out} ${x.weeks_out === 1 ? 'week' : 'weeks'} to departure`;

  return (
    <Sheet title={weekLabel(week, world.start_date)} onClose={onClose} wide>
      <div className="stack">
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <Badge tone={x.flown ? 'neutral' : 'info'}>{x.flown ? 'flown' : weeksOut}</Badge>
          <span className="small muted">{num(x.flights)} flights each way · {SHORT[lv.policy] ?? lv.policy}</span>
        </div>
        <div className="grid2">
          <div><div className="tiny muted">Sold, each way</div><div className="kpi-s">{num(Math.round(sold))} of {num(seats)}</div>
            <div className="tiny muted">{pct(seats ? sold / seats : 0)}{x.overbook_seats ? ` · ${num(Math.round(x.overbook_seats))} more on sale for no-shows` : ''}</div></div>
          <div><div className="tiny muted">Economy fare now</div><div className="kpi-s">{inr(x.fares.saver_open === false ? x.fares.flexi : x.fares.saver)}</div>
            <div className="tiny muted">{x.fares.saver_open === false ? 'Saver closed: Flexi only' : `Saver · Flexi ${inr(x.fares.flexi)}`}{x.fares.business ? ` · business ${inr(x.fares.business)}` : ''}</div></div>
          <div><div className="tiny muted">Bid price</div><div className="kpi-s">{inr(x.bid.economy)}</div>
            <div className="tiny muted">{x.bid.economy > 0 ? 'what the next economy seat is worth: no fare below it' : 'seats to spare: no seat is scarce yet'}</div></div>
          <div><div className="tiny muted">Expected by departure</div><div className="kpi-s">{x.expected_economy != null ? num(Math.round(x.expected_economy + x.sold.business_cabin)) : '–'}</div>
            <div className="tiny muted">{x.expected_economy != null ? pct((x.expected_economy + x.sold.business_cabin) / Math.max(1, seats)) : ''} of the cabin</div></div>
          <div><div className="tiny muted">Turned away (spill)</div><div className="kpi-s">{num(Math.round(x.spill))}</div>
            <div className="tiny muted">wanted a seat at the fare but none was left</div></div>
          <div><div className="tiny muted">{x.flown ? 'Flew empty (spoil)' : 'Takings so far'}</div>
            <div className="kpi-s">{x.flown ? num(Math.round(x.spoil ?? 0)) : inr(2 * x.revenue)}</div>
            <div className="tiny muted">{x.flown ? 'seats that left with nobody in them' : `both ways · average ${inr(x.avg_fare)}`}</div></div>
        </div>

        <div className="stack" style={{ gap: 4 }}>
          <h3>Booking curve</h3>
          <CurveChart label="Seats sold by weeks before departure" max={Math.max(seats + (x.overbook_seats ?? 0), ...x.curve.sold.map((v) => v ?? 0), ...x.curve.forecast.map((v) => v ?? 0))}
            fmt={(v) => num(Math.round(v))} rules={[{ v: seats, name: 'cabin' }]}
            series={[{ name: 'Sold', v: x.curve.sold }, { name: 'Forecast', v: x.curve.forecast, dash: '5 4' },
              ...(typical.some((v) => v != null) ? [{ name: 'Your usual', v: typical, dash: '1 3', color: 'var(--muted)' }] : [])]} />
          <p className="tiny muted" style={{ margin: 0 }}>Leisure travellers book early, business travellers late. A curve running ahead of your usual means demand is strong: fares can rise. Behind it, they can fall.</p>
        </div>
        <div className="stack" style={{ gap: 4 }}>
          <h3>Fare and bid price</h3>
          <CurveChart label="Open economy fare and bid price by weeks before departure" fmt={(v) => inr(v)}
            max={Math.max(...x.curve.fare.map((v) => v ?? 0), ...x.curve.bid.map((v) => v ?? 0), x.fares.reference)} rules={[{ v: x.fares.reference, name: 'usual fare' }]}
            series={[{ name: 'Fare', v: x.curve.fare }, { name: 'Bid price', v: x.curve.bid, dash: '5 4', color: 'var(--muted)' }]} />
          <p className="tiny muted" style={{ margin: 0 }}>The bid price is what the next seat is worth when the travellers still to come are counted. It rises as seats sell faster than expected; the fare never goes below it.</p>
        </div>

        <div className="kv small">
          <span>Business travellers</span><span>{num(Math.round(x.sold.business_travellers))}</span>
          <span>Leisure</span><span>{num(Math.round(x.sold.leisure))}</span>
          <span>Visiting friends and family</span><span>{num(Math.round(x.sold.visiting_friends))}</span>
          {x.sold.connections >= 0.5 && <><span>Connecting</span><span>{num(Math.round(x.sold.connections))}</span></>}
          <span>Saver · Flexi · business cabin</span><span>{num(Math.round(x.sold.saver))} · {num(Math.round(x.sold.flexi))} · {num(Math.round(x.sold.business_cabin))}</span>
          <span>Sold in the latest week</span><span>{num(Math.round(x.sold.last_week))}</span>
          <span>No-shows expected</span><span>{pct(x.noshow_share, 1)} of bookings</span>
        </div>
        {x.rivals.length > 0 && (
          <table className="table">
            <thead><tr><th>Rivals this week</th><th className="r">Flights</th><th className="r">Economy fare</th></tr></thead>
            <tbody>{x.rivals.map((r) => <tr key={r.code}><td>{r.airline}</td><td className="r num">{num(r.flights)}</td><td className="r num">{inr(r.fare)}</td></tr>)}</tbody>
          </table>
        )}

      </div>
    </Sheet>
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
        {line('Bumped', (o) => num(o.bumped, 1), (o) => o.bumped, -1)}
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
  const d = { ...now, ...pick };
  const changed = (Object.keys(pick) as (keyof typeof now)[]).filter((k) => pick[k] !== now[k]);
  const n = (routes.data?.routes ?? []).length;
  if (n === 0) return null;
  const set = (k: keyof typeof now, v: string | number) => { setPick((o) => ({ ...o, [k]: v })); setPv(null); };
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Selling across the network</h2><span className="small muted">{n} {n === 1 ? 'route' : 'routes'}</span></div>
      <p className="tiny muted" style={{ margin: 0 }}>The engine prices every seat of every flight week for you, by how fast it sells. These set how. A route or a single week can still have its own.</p>
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">How every route sells</div>
        <Seg block value={d.policy} onChange={(v) => set('policy', v)} options={(strategies.data ?? []).map((s) => ({ value: s.key, label: SHORT[s.key] ?? s.name }))} />
      </div>
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">Overbooking</div>
        <Seg block value={d.overbook} onChange={(v) => set('overbook', v)} options={OBS.map((o) => ({ value: o, label: OB_NAME[o] }))} />
        <div className="tiny muted">{OB_BLURB[d.overbook as Overbook]} The engine overbooks only where travellers do not show: more on business routes, less on leisure ones.</div>
      </div>
      <div className="stack" style={{ gap: 4 }}>
        <div className="small">Saver closes before departure</div>
        <Seg block value={String(d.saver_days)} onChange={(v) => set('saver_days', Number(v))} options={SAVER_DAYS.map((x) => ({ value: String(x), label: `${x} days` }))} />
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

/** What an alert says, and what to try. */
export function alertText(x: RmAlert) {
  const out = `${x.weeks_out} ${x.weeks_out === 1 ? 'week' : 'weeks'}`;
  switch (x.kind) {
    case 'sold_out_early': return `sold out ${out} before departure at ${inr(x.fare)}: later travellers would have paid more.`;
    case 'ahead': return `${num(x.sold)} sold against your usual ${num(x.usual)} with ${out} to go: demand is strong.`;
    case 'behind': return `${num(x.sold)} sold against your usual ${num(x.usual)} with ${out} to go: seats may fly empty.`;
  }
}

/** Home: flight weeks worth a look, across the network. */
export function RmAlerts() {
  const { ref } = useGame();
  const q = useRmAlerts();
  const nav = useNavigate();
  const list = q.data ?? [];
  if (list.length === 0) return null;
  const city = (i: string) => ref.airport[i]?.city ?? i;
  return (
    <section className="stack">
      <h2>Flight weeks to look at <Badge tone="info">{list.length}</Badge></h2>
      <div className="card stack" style={{ gap: 6 }}>
        {list.slice(0, 6).map((x) => (
          <button key={`${x.route_id}-${x.week}`} type="button" className="rm-alert" onClick={() => nav(`/route/${x.route_id}?week=${x.week}`)}>
            <b>{city(x.origin)} – {city(x.dest)}, week {x.week}</b> · {alertText(x)}
          </button>
        ))}
        {list.length > 6 && <div className="tiny muted">and {list.length - 6} more on the routes' Seats on sale.</div>}
      </div>
    </section>
  );
}
