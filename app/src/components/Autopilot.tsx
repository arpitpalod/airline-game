// Autopilot on a route (migration 0066, spec 14.54): how well the airline's own revenue management team knows the market,
// and what it is doing there. One rule behind every figure:
//   lost = of every 100 the route's last four flown flight weeks could have earned with the market fully known, the part
//          lost to the forecast, the price estimate and rivals' fares seen late;
//   band = green under `green`, orange up to `red`, red above (game values, 3 and 10);
//   the line under it = the same loss as money a week; the small chart = the same figure for each of the last 26 flown weeks.
// No button: nothing here is pressed. A headline and a line (principle 9); colour always with a word and a shape.
import { Link } from 'react-router-dom';
import { useAutopilot } from '../lib/data';
import { inr, money, plural } from '../lib/format';
import type { Autopilot, AutopilotRoute, Route } from '../lib/types';

const TONE = { green: '#0AAC23', orange: '#F18A59', red: '#DC3C3D' } as const;
const WORD = { green: 'Knows it well', orange: 'Getting there', red: 'Learning' } as const;
const CAUSE = { forecast: 'the forecast', price: 'the price estimate', rivals: 'rivals’ fares seen late' } as const;

/** Full disc: knows it well. Half: getting there. Ring: learning. */
export function HealthIcon({ band, size = 16 }: { band: 'green' | 'orange' | 'red'; size?: number }) {
  const c = TONE[band];
  return (
    <svg width={size} height={size} viewBox="0 0 16 16" aria-hidden="true" style={{ flex: 'none' }}>
      <circle cx="8" cy="8" r="6" fill={band === 'green' ? c : 'none'} stroke={c} strokeWidth="2" />
      {band === 'orange' && <path d="M8 2a6 6 0 0 1 0 12z" fill={c} />}
    </svg>
  );
}

function Scale({ a, lost }: { a: Autopilot; lost: number }) {
  const top = Math.max(2 * a.red, 20), at = (x: number) => (100 * Math.min(x, top)) / top;
  return (
    <svg width="100%" height="20" viewBox="0 0 100 20" preserveAspectRatio="none" role="img"
      aria-label={`${lost.toFixed(1)} lost in every 100. Knows it well under ${a.green}, learning above ${a.red}.`} style={{ display: 'block' }}>
      <rect x="0" y="6" width={at(a.green) - 0.6} height="8" fill={TONE.green} fillOpacity="0.35" />
      <rect x={at(a.green) + 0.6} y="6" width={at(a.red) - at(a.green) - 1.2} height="8" fill={TONE.orange} fillOpacity="0.4" />
      <rect x={at(a.red) + 0.6} y="6" width={100 - at(a.red) - 0.6} height="8" fill={TONE.red} fillOpacity="0.35" />
      <rect x={Math.max(0, Math.min(98, at(lost) - 1))} y="1" width="2" height="18" fill="var(--ink, #101828)" />
    </svg>
  );
}

function Trend({ a, points }: { a: Autopilot; points: [number, number][] }) {
  if (points.length < 3) return null;
  const W = 300, H = 56, top = Math.max(2 * a.red, ...points.map((p) => p[1]));
  const x = (i: number) => 2 + (i * (W - 4)) / (points.length - 1), y = (v: number) => 4 + (H - 8) * (1 - Math.min(v, top) / top);
  return (
    <div>
      <svg width="100%" height={H} viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" role="img"
        aria-label={`Lost in every 100, week by week over the last ${points.length} flown weeks: from ${points[0][1]} to ${points[points.length - 1][1]}`} style={{ display: 'block' }}>
        <line x1="0" x2={W} y1={y(0)} y2={y(0)} stroke="var(--line)" strokeWidth="1" vectorEffect="non-scaling-stroke" />
        <polyline points={points.map((p, i) => `${x(i).toFixed(1)},${y(p[1]).toFixed(1)}`).join(' ')} fill="none" stroke="var(--accent)" strokeWidth="2"
          strokeLinejoin="round" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
      </svg>
      <div className="row tiny muted" style={{ justifyContent: 'space-between' }}><span>{plural(points.length, 'flown week')} ago</span><span>now</span></div>
    </div>
  );
}

const startedFrom = (r: AutopilotRoute) => (r.started === 'full' ? 'started from your full study' : r.started === 'quick' ? 'started from your quick study' : 'started from a rough guess');
const faresLine = (r: AutopilotRoute) =>
  r.fares === 'done' ? 'Fares tried out' : r.fares === 'running' && (r.fares_done ?? 0) > 0 ? `Trying out fares · week ${Math.min((r.fares_done ?? 0) + 1, r.fares_weeks ?? 4)} of ${r.fares_weeks ?? 4}`
    : r.fares === 'soon' || r.fares === 'running' ? 'Trying out fares · starts next week' : r.fares === 'early' ? `Trying out fares · starts after ${plural(r.fares_in ?? 1, 'more flown week')}` : null;

/** On the route page, in place of the price test's card. */
export function AutopilotCard({ route }: { route: Route }) {
  const a = useAutopilot(route.id).data;
  const r = a?.routes[0];
  if (!a || !r) return null;   // autopilot knows every market in this world, or fares are on the price list
  const fares = faresLine(r);
  return (
    <div className="card stack" data-autopilot="route" data-band={r.band ?? 'none'}>
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Autopilot</h2>
        {r.band && <span className="row small" style={{ gap: 6, fontWeight: 600 }}><HealthIcon band={r.band} />{WORD[r.band]}</span>}</div>
      {r.lost != null && r.band ? (
        <>
          <div><div className="chair-score" data-autopilot-lost><span style={{ marginRight: 4 }}>{money.symbol}</span>{r.lost.toFixed(1)}</div>
            <p className="small" style={{ marginTop: 2 }}>lost in every {money.symbol}100 by not knowing this market yet · {inr(r.lost_week)} a week</p></div>
          <Scale a={a} lost={r.lost} />
          <Trend a={a} points={r.trend} />
        </>
      ) : <p className="small">No flight week flown yet</p>}
      <div className="small" data-autopilot-doing style={{ borderTop: '1px solid var(--line)', paddingTop: 8 }}>
        <div>Counting travellers · {plural(r.flown, 'flight week')} flown · {startedFrom(r)}</div>
        {fares && <div style={{ marginTop: 4 }}>{fares}</div>}
      </div>
    </div>
  );
}

/** Every route, least known first, with what that costs a week. On the routes screen; on Home (quiet) only while a route
 *  is red or orange. */
export function AutopilotList({ quiet }: { quiet?: boolean } = {}) {
  const a = useAutopilot().data;
  const known = (a?.routes ?? []).filter((r) => r.band);
  if (!a || known.length === 0) return null;
  const worst = known.filter((r) => r.band !== 'green'), well = known.length - worst.length;
  if (quiet && worst.length === 0) return null;
  const lead = (r: AutopilotRoute) => (r.by ? (Object.entries(r.by) as [keyof typeof CAUSE, number][]).sort((p, q) => q[1] - p[1])[0][0] : 'forecast');
  return (
    <div className="card stack" data-autopilot="list">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Autopilot</h2><span className="small muted">least known first</span></div>
      {worst.slice(0, 6).map((r) => (
        <Link key={r.route_id} to={`/route/${r.route_id}`} className="row" data-autopilot-row={r.band}
          style={{ gap: 10, justifyContent: 'space-between', borderTop: '1px solid var(--line)', paddingTop: 8, color: 'inherit', textDecoration: 'none' }}>
          <span className="row" style={{ gap: 10, minWidth: 0 }}><HealthIcon band={r.band!} />
            <span style={{ minWidth: 0 }}><strong>{r.origin}–{r.dest}</strong>
              <span className="small muted" style={{ display: 'block' }}>{WORD[r.band!]} · mostly {CAUSE[lead(r)]} · {plural(r.flown, 'week')} flown</span></span></span>
          <span style={{ textAlign: 'right', whiteSpace: 'nowrap' }}><strong>{inr(r.lost_week)}</strong><span className="small muted" style={{ display: 'block' }}>a week</span></span>
        </Link>
      ))}
      {worst.length === 0 && <p className="small">Knows every route well</p>}
      {worst.length > 0 && well > 0 && <p className="small muted">{plural(well, 'more route')} known well</p>}
    </div>
  );
}
