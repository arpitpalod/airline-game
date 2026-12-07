// The CEO's chair for one market, its first three parts (migration 0060, spec 14.48; section 21): capacity first, then
// the score of the last four flown flight weeks, then where the gap went, by cause. Revenue and RASK only; a headline
// and a line, nothing to read up on (principle 9). The picture, the call and the analyst's chair follow in later merges.
import { useChair } from '../lib/data';
import { inr, num, pct, plural, unit } from '../lib/format';
import type { Route } from '../lib/types';
import { Bar, Kpi } from './ui';

const CAUSES: { key: 'forecast' | 'price' | 'rivals' | 'ways'; name: string }[] = [
  { key: 'forecast', name: 'Forecast' },
  { key: 'price', name: 'Price sensitivity' },
  { key: 'rivals', name: 'Rival fares' },
  { key: 'ways', name: 'Selling way' },
];

export function ChairCeo({ route }: { route: Route }) {
  const c = useChair(route.id);
  const d = c.data;
  if (!d) return null;
  const cap = d.capacity, s = d.score;
  const flown = d.weeks > 0 && cap.seats > 0;
  const span = `last ${plural(d.weeks, 'week')}`;
  const top = cap.rivals[0];
  const rask = s.ask > 0 ? s.earned / s.ask : null, raskCould = s.ask > 0 ? s.could / s.ask : null;
  const netRask = s.network_ask > 0 ? s.network_earned / s.network_ask : null;
  const gap = Math.max(0, s.could - s.earned);
  const share = s.could > 0 ? Math.min(1, s.earned / s.could) : null;
  const others = s.others_could > 0 ? Math.min(1, s.others_earned / s.others_could) : null;
  const rows = CAUSES.map((x) => ({ ...x, amount: Math.max(0, d.why[x.key]) })).filter((x) => x.amount >= 1 && x.amount >= gap * 0.005)
    .sort((a, b) => b.amount - a.amount);
  return (
    <>
      <div className="card stack" data-chair="capacity">
        <div className="card-title" style={{ marginBottom: 0 }}><h2>Capacity</h2>{flown && <span className="small muted">{span}</span>}</div>
        <div className="grid2">
          <Kpi label="Seats a week" value={num(cap.seats_week)} note={`${plural(cap.trips_week, 'flight')} each way`} />
          <Kpi label="Share of seats" value={cap.seats_all > 0 ? pct(cap.seats_week / cap.seats_all) : '–'}
            note={top && cap.seats_all > 0 ? `${top.name} ${pct(top.seats / cap.seats_all)}` : 'Nobody else flies it'} />
          {flown && <Kpi label="Load factor" value={pct(cap.flew / cap.seats)} />}
          {flown && <Kpi label="Wanted every 100 seats" value={num(Math.round(((cap.flew + cap.turned_away) / cap.seats) * 100))}
            note={`${num(cap.turned_away)} turned away`} />}
        </div>
        {flown && rask != null && (
          <p className="small" data-chair-rask>RASK here {unit(rask, 2)}{netRask != null && s.others_could > 0 ? ` · across your network ${unit(netRask, 2)}` : ''}</p>
        )}
        {flown && cap.connecting > 0 && <p className="small muted">{pct(cap.connecting / cap.seats)} of these seats carry connecting travellers</p>}
        {flown && cap.more_seats > 0 && <p className="small" data-chair-more>Up to {inr(cap.more_seats)} more with seats to spare</p>}
      </div>

      {flown && share != null && (
        <div className="card stack" data-chair="score">
          <div className="card-title" style={{ marginBottom: 0 }}><h2>Score</h2><span className="small muted">{span}</span></div>
          <div>
            <div className="chair-score" data-chair-share>{pct(share)}</div>
            <p className="small" style={{ marginTop: 2 }}>of what this market could earn · {inr(s.earned)} of a possible {inr(s.could)}</p>
          </div>
          <div className="grid2">
            <Kpi label="RASK now" value={unit(rask, 2)} />
            <Kpi label="RASK possible" value={unit(raskCould, 2)} note={rask != null && raskCould != null ? `${unit(raskCould - rask, 2)} more a seat-km` : undefined} />
            <Kpi label="Spill" value={inr(s.spill)} note="Sold too cheap, or ran out of seats" />
            <Kpi label="Spoil" value={inr(s.spoil)} note="Seats flew empty" />
          </div>
          {others != null && <p className="small muted">Your other markets average {pct(others)}</p>}
        </div>
      )}

      {flown && gap >= 1 && rows.length > 0 && (
        <div className="card stack" data-chair="why">
          <div className="card-title" style={{ marginBottom: 0 }}><h2>Where the {inr(gap)} went</h2></div>
          {rows.map((x) => (
            <div key={x.key} data-chair-cause={x.key}>
              <div className="row" style={{ justifyContent: 'space-between', alignItems: 'baseline' }}>
                <strong>{x.name}</strong>
                <span>{inr(x.amount)}{s.ask > 0 && <span className="small muted"> · RASK {unit(-x.amount / s.ask, 2)}</span>}</span>
              </div>
              <Bar value={x.amount / gap} />
            </div>
          ))}
        </div>
      )}
    </>
  );
}
