// The data bank (migration 0053, spec 14.41 and section 21): a route's truth for any pair and flight week, flown or
// not, and the airlines flying it. Game admins only, read only; the server checks it and works every figure out afresh.
import { useSearchParams } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { inr, num, pct, unit, weekLabel, whole } from '../../lib/format';
import { Badge, Empty, ErrorBox, Field, Kpi, Loading, PageHeader, Stepper } from '../../components/ui';

type ByType = { business: number; leisure: number; budget: number };
type Airline = {
  code: string; name: string; computer: boolean; flights: number; seats_economy: number; seats_business: number; seat_km: number;
  booked: { business_in_economy: number; leisure: number; budget: number; business_cabin: number; flexi: number | null; connecting: number };
  fares: { saver: number | null; flexi: number | null; business: number | null; saver_open: boolean | null };
  seat_value: { economy: number | null; business: number | null };
  revenue: number; connecting_revenue: number; expected_economy: number | null; turned_away: number;
  flown: { economy: number; business: number; revenue: number; no_shows: number; denied: number; empty: number | null } | null;
  curve: { sold: (number | null)[] | null; fare: (number | null)[] | null; seat_value: (number | null)[] | null };
  by_hand: Record<string, unknown> | null; selling_way: string | null;
  // 0056: a flown flight week's score (each way for the week): earned of what it could have earned with the same seats
  score?: { earned: number; could: number; share: number | null; spoil: number; spill: number; more_seats: number; seat_worth: number;
            rask: number | null; rask_could: number | null; carried: number; could_carry: number; wanted: number; seats: number;
            since_week: number; whole: boolean; flown_weeks?: number | null;
            causes?: { forecast: number; price_sensitivity: number; rival_fares: number; selling_way: number } | null } | null;
  // 0057: what autopilot believes about the route and this flight week, against the truth
  autopilot?: { flown_weeks: number; first_guess: string; forecast_pct: number; route_pct: number; price_estimate: number; price_truth: number } | null;
  // 0054: the flight week, week of selling by week of selling, nearest first
  history?: { weeks_out: number; business: number; leisure: number; budget: number; business_cabin: number; saver: number | null;
              rival_low: number | null; turned_away: number; taken: number; by_hand: boolean; booked?: number;
              // 0082: which fare sold how many seats that week of selling (null: sold before the record was kept)
              fares?: { saver: number | null; flexi: number; business: number | null; saver_seats: number; flexi_seats: number;
                        business_seats: number; connecting: number; money: number; steps: number }[] | null }[];
};
export type DataBankRoute = {
  pair: { a: string; b: string; city_a: string; city_b: string; km: number; international: boolean; week: number; week_now: number; flown: boolean };
  travellers: {
    expected: ByType & { all: number }; truth: ByType & { all: number }; share: ByType;
    parts: { ordinary_week: ByType; season: ByType; growth: number; festival: ByType; hidden: ByType; swing: number };
    festivals: string[]; hidden_demand: { kind: string; factor: number }[];
  };
  booking_curve: { weeks_out: number[]; business: number[]; leisure: number[]; budget: number[]; all: number[] };
  fares: { reference: number; business_cabin: number; at_fare: ({ pct: number; fare: number; all: number } & ByType)[] };
  sensitivity: { market_factor?: number; fall_pct: ByType; by_weeks_out: { weeks_out: string; fall_pct: number; business_share: number }[]; switch_keep_pct: ByType };
  connections: {
    stop_pct_of_fare: ByType; detour_pct_of_fare: ByType; turned_away_try_a_connection: boolean;
    could_flow: { pair: string; change_at: string; other_sector: string; travellers: number; detour_pct: number }[];
  };
  /** 0072: connections over this city pair, and over this sector as one flight of a connection */
  conn?: {
    rule: { times_direct_at_most: number; each_flight_at_least_km: number; cut_at_most: number; cut_per_empty_share: number; pair_fare: number; cheapest_nonstop: number | null; reference_fare: number };
    sold: { airline: string; name: string; change_at: string; week: number | null; week_fare: number | null; last4: number; last4_money: number }[];
    offered: { airline: string; name: string; change_at: string; both_sell: boolean; times_direct: number }[];
    through: { airports: number; largest: { change_at: string; city: string; km: number; times_direct: number; fare: number; fare_deepest: number; wins_pct: number; wins_pct_deepest: number }[] };
    flows: { airline: string; pair: string; change_at: string; travellers: number; money_here: number }[];
  } | null;
  no_shows_pct: ByType;
  limits: { airports: { iata: string; runway_class: number; slots_a_day: number | null }[]; seats_between_countries: { country: string; allowed: number | null; used: number | null } | null };
  study: { flown: boolean; flying_day?: number; turned_away_day?: number; load?: number; untapped_day?: number; quick_width: number; full_width: number; next_quarter: number };
  year: { week: number; expected: number; truth: number; festival: string[]; hidden: boolean }[];
  airlines: Airline[];
};
type Pair = { a: string; b: string; airlines: number };
type Pairs = { week: number; region: string; pairs: Pair[]; by_connection?: Pair[]; by_nobody?: Pair[]; by_connection_all?: number; by_nobody_all?: number };

const TYPES = [['business', 'Business', '#2457C5'], ['leisure', 'Leisure', '#0E8C7A'], ['budget', 'Budget', '#7B4BB3']] as const;

export function DataBank() {
  const { profile, world } = useGame();
  const admin = !!profile?.is_admin;
  const pairs = useQuery({ queryKey: ['databank', world.id, 'pairs'], enabled: admin, queryFn: () => call<Pairs>('data_bank_pairs', { p_world: world.id }) });
  const [pick, setPick] = useState<string>('');           // 'AAA-BBB', or 'other'
  const [a, setA] = useState(''); const [b, setB] = useState('');
  const [sp] = useSearchParams();   // ?week=18 opens on a flight week
  const [week, setWeek] = useState<number | null>(Number(sp.get('week')) >= 1 ? Math.floor(Number(sp.get('week'))) : null);
  const first = pairs.data?.pairs[0];
  const sel = pick === 'other' ? (a.length === 3 && b.length === 3 ? [a, b] : null) : pick ? pick.split('-') : first ? [first.a, first.b] : null;
  const wk = week ?? (pairs.data ? pairs.data.week + 6 : null);
  const q = useQuery({
    queryKey: ['databank', world.id, sel?.[0], sel?.[1], wk], enabled: admin && !!sel && wk != null, retry: false,
    queryFn: () => call<DataBankRoute>('data_bank', { p_world: world.id, p_a: sel![0], p_b: sel![1], p_week: wk }),
  });
  if (!admin) return <Empty title="Admins only" />;
  const d = q.data;

  return (
    <div className="stack-lg">
      <PageHeader title="Data bank" sub={`${world.name} · read only`} back="/admin" />
      <div className="card stack">
        <Field label="Sector">
          <select className="input" value={pick || (first ? `${first.a}-${first.b}` : 'other')} onChange={(e) => setPick(e.target.value)}>
            <optgroup label="Flown nonstop">
              {(pairs.data?.pairs ?? []).map((p) => <option key={`${p.a}-${p.b}`} value={`${p.a}-${p.b}`}>{p.a} – {p.b} · {p.airlines} {p.airlines === 1 ? 'airline' : 'airlines'}</option>)}
            </optgroup>
            {!!pairs.data?.by_connection?.length && (
              <optgroup label={`Joined by connection only (${pairs.data.by_connection_all})`}>
                {pairs.data.by_connection.map((p) => <option key={`c${p.a}-${p.b}`} value={`${p.a}-${p.b}`}>{p.a} – {p.b} · {p.airlines} connecting</option>)}
              </optgroup>
            )}
            {!!pairs.data?.by_nobody?.length && (
              <optgroup label={`Joined by nobody, though a hub could (${pairs.data.by_nobody_all})`}>
                {pairs.data.by_nobody.map((p) => <option key={`n${p.a}-${p.b}`} value={`${p.a}-${p.b}`}>{p.a} – {p.b} · {p.airlines} could</option>)}
              </optgroup>
            )}
            <option value="other">Another pair, flown or not</option>
          </select>
        </Field>
        {(pick === 'other' || (!first && !pairs.isLoading)) && (
          <div className="row">
            <input className="input" aria-label="First airport" placeholder="DEL" maxLength={3} value={a} onChange={(e) => { setPick('other'); setA(e.target.value.toUpperCase()); }} />
            <input className="input" aria-label="Second airport" placeholder="PAT" maxLength={3} value={b} onChange={(e) => { setPick('other'); setB(e.target.value.toUpperCase()); }} />
          </div>
        )}
        {wk != null && <Stepper label="Flight week" value={wk} min={1} onChange={setWeek} format={(v) => `Week ${v}`} />}
        {wk != null && <div className="tiny muted">{weekLabel(wk, world.start_date)}{pairs.data ? ` · now week ${pairs.data.week}` : ''}</div>}
      </div>
      {q.isLoading && <Loading />}
      {q.error && <ErrorBox error={q.error} />}
      {d && <>
        <Travellers d={d} />
        <Year d={d} week={d.pair.week} onPick={setWeek} />
        <Curve d={d} />
        <Fares d={d} />
        <Price d={d} />
        <Connections d={d} />
        <Other d={d} />
        <Airlines d={d} />
      </>}
    </div>
  );
}

function Split({ v }: { v: ByType }) {
  const tot = v.business + v.leisure + v.budget || 1;
  return (
    <div className="stack" style={{ gap: 6 }}>
      <div style={{ display: 'flex', gap: 2, height: 12 }} role="img" aria-label="Business, leisure and budget travellers">
        {TYPES.map(([k, , c]) => <div key={k} style={{ flex: v[k], background: c, borderRadius: 3 }} />)}
      </div>
      <div className="row tiny" style={{ flexWrap: 'wrap', gap: '4px 14px' }}>
        {TYPES.map(([k, n, c]) => <span key={k}><span style={{ display: 'inline-block', width: 10, height: 10, borderRadius: 3, background: c, marginRight: 5 }} />{n} <strong className="num">{num(v[k])}</strong> · {pct(v[k] / tot)}</span>)}
      </div>
    </div>
  );
}

function Travellers({ d }: { d: DataBankRoute }) {
  const t = d.travellers; const p = t.parts;
  const row = (label: string, f: (k: keyof ByType) => string) => (
    <tr><td>{label}</td>{TYPES.map(([k]) => <td key={k} className="r num">{f(k)}</td>)}</tr>
  );
  return (
    <div className="card stack">
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <h2>{d.pair.city_a} – {d.pair.city_b}</h2>
        <Badge tone={d.pair.flown ? 'neutral' : 'info'}>{d.pair.flown ? 'Flown' : 'Yet to fly'}</Badge>
      </div>
      <div className="grid4-d">
        <Kpi label="Travellers that week" value={num(t.truth.all)} note="the truth" />
        <Kpi label="Airlines expect" value={num(t.expected.all)} note={`${t.truth.all >= t.expected.all ? '+' : ''}${pct(t.truth.all / (t.expected.all || 1) - 1)} against it`} />
        <Kpi label="Reference fare" value={inr(d.fares.reference)} note={`${num(d.pair.km)} km`} />
        <Kpi label="Sector" value={`${d.pair.a} – ${d.pair.b}`} note={d.pair.international ? 'international' : 'domestic'} />
      </div>
      <Split v={t.truth} />
      {(t.festivals.length > 0 || t.hidden_demand.length > 0) && (
        <div className="row" style={{ flexWrap: 'wrap' }}>
          {t.festivals.map((f) => <Badge key={f} tone="warn">{f}</Badge>)}
          {t.hidden_demand.map((g, i) => <Badge key={i} tone="accent">Hidden: {g.kind.replace(/_/g, ' ')} ×{g.factor}</Badge>)}
        </div>
      )}
      <table className="table fit">
        <thead><tr><th>How the week is made</th>{TYPES.map(([k, n]) => <th key={k} className="r">{n}</th>)}</tr></thead>
        <tbody>
          {row('An ordinary week', (k) => num(p.ordinary_week[k]))}
          {row('Season', (k) => `×${num(p.season[k], 2)}`)}
          {row('Growth so far', () => `×${num(p.growth, 2)}`)}
          {row('Festivals and events', (k) => `×${num(p.festival[k], 2)}`)}
          {row('Airlines expect', (k) => num(t.expected[k]))}
          {row('Hidden demand', (k) => `×${num(p.hidden[k], 2)}`)}
          {row('This week\'s swing', () => `×${num(p.swing, 2)}`)}
          {row('The truth', (k) => num(t.truth[k]))}
        </tbody>
      </table>
    </div>
  );
}

function Year({ d, week, onPick }: { d: DataBankRoute; week: number; onPick: (w: number) => void }) {
  const max = Math.max(...d.year.map((y) => y.truth), 1);
  return (
    <div className="card stack">
      <h2>The year ahead</h2>
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(13, minmax(0, 1fr))', gap: 3, alignItems: 'end' }}>
        {d.year.map((y) => (
          <button key={y.week} type="button" onClick={() => onPick(y.week)} aria-label={`Week ${y.week}, ${num(y.truth)} travellers${y.festival.length ? `, ${y.festival.join(', ')}` : ''}${y.hidden ? ', hidden demand' : ''}`}
            aria-pressed={y.week === week} title={`Week ${y.week}`}
            style={{ border: 0, padding: 0, background: 'transparent', cursor: 'pointer', display: 'flex', flexDirection: 'column', justifyContent: 'flex-end', height: 56 }}>
            <span style={{ display: 'block', height: Math.max(4, Math.round(44 * y.truth / max)), borderRadius: 3,
              background: y.week === week ? 'var(--accent)' : y.hidden ? '#7B4BB3' : y.festival.length ? '#E3A008' : '#C9D3CF' }} />
            <span className="num" style={{ fontSize: 9, color: 'var(--muted)', lineHeight: '12px' }}>{y.week}</span>
          </button>
        ))}
      </div>
      <div className="row tiny muted" style={{ flexWrap: 'wrap', gap: '4px 14px' }}>
        <span><span style={{ display: 'inline-block', width: 10, height: 10, borderRadius: 3, background: '#E3A008', marginRight: 5 }} />Festival or event</span>
        <span><span style={{ display: 'inline-block', width: 10, height: 10, borderRadius: 3, background: '#7B4BB3', marginRight: 5 }} />Hidden demand</span>
        <span><span style={{ display: 'inline-block', width: 10, height: 10, borderRadius: 3, background: 'var(--accent)', marginRight: 5 }} />Week shown</span>
      </div>
    </div>
  );
}

// seats sold, share and fare lines share one small frame: x from far (left) to departure (right), y from 0 at the bottom
function Lines({ series, n, label, yMax, fmt }: { series: { color: string; dash?: boolean; pts: (number | null)[] }[]; n: number; label: string; yMax: number; fmt: (v: number) => string }) {
  const W = 326, H = 130, x = (i: number) => 30 + (i / Math.max(1, n - 1)) * 288, y = (v: number) => 106 - (v / (yMax || 1)) * 92;
  const path = (pts: (number | null)[]) => { let s = ''; let pen = false; pts.forEach((v, i) => { if (v == null) { pen = false; return; } s += `${pen ? 'L' : 'M'}${x(i).toFixed(1)},${y(v).toFixed(1)}`; pen = true; }); return s; };
  return (
    <svg viewBox={`0 0 ${W} ${H}`} width="100%" role="img" aria-label={label}>
      <line x1="30" x2="318" y1="106" y2="106" stroke="#D5DDDA" />
      <line x1="30" x2="318" y1="14" y2="14" stroke="#EEF1F0" />
      <text x="26" y="110" textAnchor="end" fontSize="10" fill="#667085">0</text>
      <text x="26" y="18" textAnchor="end" fontSize="10" fill="#667085">{fmt(yMax)}</text>
      {series.map((s, i) => <path key={i} d={path(s.pts)} fill="none" stroke={s.color} strokeWidth="2.2" strokeDasharray={s.dash ? '5 4' : undefined} />)}
      <text x="30" y="124" fontSize="10" fill="#667085">{n - 1} weeks out</text>
      <text x="318" y="124" textAnchor="end" fontSize="10" fill="#667085">departure</text>
    </svg>
  );
}

function Curve({ d }: { d: DataBankRoute }) {
  const c = d.booking_curve; const at = (arr: number[], out: number) => arr[c.weeks_out.indexOf(out)];
  return (
    <div className="card stack">
      <h2>Booking curve</h2>
      <Lines n={c.weeks_out.length} yMax={1} fmt={() => '100%'} label="Share of the week's travellers who have come to book, by weeks out"
        series={[...TYPES.map(([k, , col]) => ({ color: col, pts: c[k] })), { color: '#13201E', dash: true, pts: c.all }]} />
      <table className="table fit">
        <thead><tr><th>Come to book by</th>{TYPES.map(([k, n]) => <th key={k} className="r">{n}</th>)}<th className="r">All</th></tr></thead>
        <tbody>
          {[26, 12, 8, 4, 2, 1].map((o) => <tr key={o}><td>{o} {o === 1 ? 'week' : 'weeks'} out</td>{TYPES.map(([k]) => <td key={k} className="r num">{pct(at(c[k], o))}</td>)}<td className="r num strong">{pct(at(c.all, o))}</td></tr>)}
        </tbody>
      </table>
    </div>
  );
}

function Fares({ d }: { d: DataBankRoute }) {
  const f = d.fares; const max = Math.max(...f.at_fare.map((r) => r.all), 1);
  return (
    <div className="card stack">
      <h2>Fare range</h2>
      <p className="tiny muted">One airline alone, two round trips a day.</p>
      <table className="table fit">
        <thead><tr><th>Fare</th><th className="r">Travellers</th><th style={{ width: '40%' }} /></tr></thead>
        <tbody>
          {f.at_fare.filter((r) => r.pct % 20 === 0 || r.pct === 50).map((r) => (
            <tr key={r.pct}>
              <td className="num">{inr(r.fare)}{r.pct === 100 ? <span className="tiny muted"> reference</span> : null}</td>
              <td className="r num">{num(r.all)}</td>
              <td><div style={{ display: 'flex', gap: 1, height: 10 }}>{TYPES.map(([k, , c]) => <div key={k} style={{ width: `${(100 * r[k]) / max}%`, background: c, borderRadius: 2 }} />)}</div></td>
            </tr>
          ))}
        </tbody>
      </table>
      <div className="tiny muted">Business cabin reference {inr(f.business_cabin)}</div>
    </div>
  );
}

function Price({ d }: { d: DataBankRoute }) {
  const s = d.sensitivity;
  return (
    <div className="card stack">
      <div className="card-title"><h2>Price sensitivity</h2>{s.market_factor != null && <span className="small muted">{num(s.market_factor, 2)} × the region's</span>}</div>
      <table className="table fit">
        <thead><tr><th>A fare 10% up</th>{TYPES.map(([k, n]) => <th key={k} className="r">{n}</th>)}</tr></thead>
        <tbody>
          <tr><td>Bookings lost</td>{TYPES.map(([k]) => <td key={k} className="r num">{num(s.fall_pct[k], 1)}%</td>)}</tr>
          <tr><td>Flyers kept against an equal rival</td>{TYPES.map(([k]) => <td key={k} className="r num">{num(s.switch_keep_pct[k], 1)}%</td>)}</tr>
          <tr><td>No-shows</td>{TYPES.map(([k]) => <td key={k} className="r num">{num(d.no_shows_pct[k], 1)}%</td>)}</tr>
        </tbody>
      </table>
      <table className="table fit">
        <thead><tr><th>Weeks out</th><th className="r">Bookings lost</th><th className="r">Business share</th></tr></thead>
        <tbody>{s.by_weeks_out.map((r) => <tr key={r.weeks_out}><td>{r.weeks_out}</td><td className="r num">{num(r.fall_pct, 1)}%</td><td className="r num">{pct(r.business_share)}</td></tr>)}</tbody>
      </table>
    </div>
  );
}

function Connections({ d }: { d: DataBankRoute }) {
  const c = d.connections;
  const x = d.conn;
  return (
    <div className="card stack">
      <h2>Connections</h2>
      <table className="table fit">
        <thead><tr><th>Worth, as a share of the fare</th>{TYPES.map(([k, n]) => <th key={k} className="r">{n}</th>)}</tr></thead>
        <tbody>
          <tr><td>A stop on the way</td>{TYPES.map(([k]) => <td key={k} className="r num">{num(c.stop_pct_of_fare[k])}%</td>)}</tr>
          <tr><td>Twice the distance</td>{TYPES.map(([k]) => <td key={k} className="r num">{num(c.detour_pct_of_fare[k])}%</td>)}</tr>
        </tbody>
      </table>
      {x && (
        <>
          <p className="small" style={{ margin: 0 }} data-conn-rule>
            A connection may be {x.rule.times_direct_at_most} times direct at most, each flight {num(x.rule.each_flight_at_least_km)} km or more, and sells at this pair's own fare, {inr(x.rule.pair_fare)} ({x.rule.cheapest_nonstop != null ? 'the cheapest nonstop' : 'its reference fare, nobody flies it'}), less each flight's cut: the share of its seats expected to fly empty, {Math.round(100 * x.rule.cut_at_most)}% at most
          </p>
          {x.sold.length === 0 ? <p className="small muted" data-conn-sold>Nobody has sold a connection over this pair.</p> : (
            <table className="table fit" data-conn-sold>
              <thead><tr><th>Sells a connection</th><th>Changing at</th><th className="r">This week</th><th className="r">Last 4 flown</th></tr></thead>
              <tbody>{x.sold.map((r) => <tr key={r.airline + r.change_at}><td>{r.name}<div className="tiny muted">{r.airline}</div></td><td>{r.change_at}</td>
                <td className="r num">{r.week != null ? num(r.week) : '–'}{r.week_fare != null && <div className="tiny muted">{inr(r.week_fare)} each</div>}</td>
                <td className="r num">{num(r.last4)}<div className="tiny muted">{inr(r.last4_money)}</div></td></tr>)}</tbody>
            </table>
          )}
          {x.offered.length > 0 && (
            <table className="table fit" data-conn-offered>
              <thead><tr><th>Two routes join it</th><th>Changing at</th><th className="r">Times direct</th><th>Both sell connections</th></tr></thead>
              <tbody>{x.offered.map((r) => <tr key={r.airline + r.change_at}><td>{r.name}</td><td>{r.change_at}</td><td className="r num">{r.times_direct}</td><td>{r.both_sell ? 'Yes' : 'No'}</td></tr>)}</tbody>
            </table>
          )}
          {x.through.largest.length === 0 ? <p className="small muted" data-conn-through>No airport joins this pair within the limit.</p> : (
            <table className="table fit" data-conn-through>
              <thead><tr><th>Could be joined through ({x.through.airports} airports, busiest first)</th><th className="r">Times direct</th><th className="r">Fare<div className="tiny muted">no cut, deepest</div></th><th className="r">Wins, if the only way</th></tr></thead>
              <tbody>{x.through.largest.map((r) => <tr key={r.change_at}><td>{r.change_at} {r.city}<div className="tiny muted">{num(r.km)} km</div></td><td className="r num">{r.times_direct}</td><td className="r num">{inr(r.fare)}<div className="tiny muted">{inr(r.fare_deepest)}</div></td><td className="r num">{r.wins_pct}%<div className="tiny muted">{r.wins_pct_deepest}%</div></td></tr>)}</tbody>
            </table>
          )}
          {x.flows.length > 0 && (
            <table className="table fit" data-conn-flows>
              <thead><tr><th>Flowed over this sector, last 4 flown</th><th>Changing at</th><th className="r">Travellers</th><th className="r">Money here</th></tr></thead>
              <tbody>{x.flows.map((r) => <tr key={r.airline + r.pair + r.change_at}><td>{r.pair}<div className="tiny muted">{r.airline}</div></td><td>{r.change_at}</td><td className="r num">{num(r.travellers)}</td><td className="r num">{inr(r.money_here)}</td></tr>)}</tbody>
            </table>
          )}
        </>
      )}
      {c.could_flow.length === 0 ? <p className="small muted">No pair could sensibly connect over this sector.</p> : (
        <table className="table fit">
          <thead><tr><th>Could flow over it</th><th>Changing at</th><th className="r">Travellers a week</th></tr></thead>
          <tbody>{c.could_flow.map((r) => <tr key={r.pair + r.change_at}><td>{r.pair}<div className="tiny muted">with {r.other_sector} · {r.detour_pct}% longer</div></td><td>{r.change_at}</td><td className="r num">{num(r.travellers)}</td></tr>)}</tbody>
        </table>
      )}
    </div>
  );
}

function Other({ d }: { d: DataBankRoute }) {
  const s = d.study; const l = d.limits.seats_between_countries;
  const range = (v: number, w: number) => `${num(v * (1 - w))} to ${num(v * (1 + w))}`;
  const v = s.flown ? s.flying_day ?? 0 : s.untapped_day ?? 0;
  return (
    <div className="card stack">
      <h2>A study here, and limits</h2>
      <table className="table fit">
        <tbody>
          <tr><td>{s.flown ? 'Flying a day, each way' : 'Would fly a day, each way'}</td><td className="r num strong">{num(v)}</td></tr>
          <tr><td>A quick study would say</td><td className="r num">{range(v, s.quick_width)}</td></tr>
          <tr><td>A full study would say</td><td className="r num">{range(v, s.full_width)}</td></tr>
          {s.flown && <tr><td>Turned away a day · seats filled</td><td className="r num">{num(s.turned_away_day)} · {pct(s.load)}</td></tr>}
          <tr><td>Next quarter against today</td><td className="r num">×{num(s.next_quarter, 2)}</td></tr>
          {d.limits.airports.map((ap) => <tr key={ap.iata}><td>{ap.iata} slots a day · runway class</td><td className="r num">{ap.slots_a_day == null ? 'not limited' : num(ap.slots_a_day)} · {ap.runway_class}</td></tr>)}
          {l && <tr><td>Seats a week with {l.country}</td><td className="r num">{l.allowed == null ? 'not limited' : `${num(l.used)} of ${num(l.allowed)}`}</td></tr>}
        </tbody>
      </table>
    </div>
  );
}

function Airlines({ d }: { d: DataBankRoute }) {
  const seats = d.airlines.reduce((s, x) => s + x.seats_economy + x.seats_business, 0) || 1;
  if (d.airlines.length === 0) return <div className="card"><h2>Airlines flying it</h2><p className="small muted">Nobody has seats on sale for week {d.pair.week}.</p></div>;
  return (
    <div className="stack">
      <h2>Airlines flying it</h2>
      {d.airlines.map((x) => {
        const sold = x.booked.business_in_economy + x.booked.leisure + x.booked.budget + x.booked.business_cabin;
        const own = x.seats_economy + x.seats_business;
        const rev = x.flown ? x.flown.revenue : x.revenue;
        const curve = (x.curve.sold ?? []).slice().reverse();          // kept nearest week first: draw far to near
        const fares = (x.curve.fare ?? []).slice().reverse();
        const hand = x.by_hand ? Object.entries(x.by_hand).filter(([, v]) => v != null) : [];
        const hist = x.history ?? [];
        return (
          <div key={x.code} className="card stack">
            <div className="row" style={{ justifyContent: 'space-between' }}>
              <div><strong>{x.name}</strong> <span className="muted num">{x.code}</span></div>
              <Badge tone={x.computer ? 'neutral' : 'info'}>{x.computer ? 'Computer-run' : 'Player'}</Badge>
            </div>
            <div className="grid4-d">
              <Kpi label="Seats" value={num(own)} note={`${num(x.flights)} flights each way · ${pct(own / seats)} of the seats`} />
              <Kpi label={x.flown ? 'Flown' : 'Sold so far'} value={pct((x.flown ? x.flown.economy + x.flown.business : sold) / (own || 1))} note={x.flown ? `${num(x.flown.empty)} seats empty` : `${num(sold)} booked`} />
              <Kpi label="Revenue" value={inr(rev)} note={x.seat_km ? `RASK ${unit(rev / x.seat_km, 2)}${x.flown ? '' : ' so far'}` : undefined} />
              <Kpi label="Saver fare" value={x.fares.saver == null ? '–' : inr(x.fares.saver)} note={x.seat_value.economy == null ? undefined : `seat value ${inr(x.seat_value.economy)}`} />
            </div>
            <Split v={{ business: x.booked.business_in_economy + x.booked.business_cabin, leisure: x.booked.leisure, budget: x.booked.budget }} />
            {x.score && x.score.share != null && (
              <div className="grid4-d">
                <Kpi label="Earned of what it could" value={pct(x.score.share)} note={`${inr(x.score.earned)} of ${inr(x.score.could)}${x.score.whole ? '' : ` · since week ${x.score.since_week}`}`} />
                <Kpi label="RASK" value={x.score.rask == null ? '–' : unit(x.score.rask, 2)} note={x.score.rask_could == null ? undefined : `could be ${unit(x.score.rask_could, 2)}`} />
                <Kpi label="Seats flown empty" value={inr(x.score.spoil)} note={`${num(x.score.carried)} carried · ${num(x.score.could_carry)} could be`} />
                <Kpi label="Sold too cheaply" value={inr(x.score.spill)} note={x.score.seat_worth > 0 ? `a seat was worth ${inr(x.score.seat_worth)}` : 'seats to spare'} />
              </div>
            )}
            {x.score?.causes && (
              <div className="grid4-d">
                <Kpi label="Lost to the forecast" value={inr(x.score.causes.forecast)} />
                <Kpi label="To the price estimate" value={inr(x.score.causes.price_sensitivity)} />
                <Kpi label="To rivals seen late" value={inr(x.score.causes.rival_fares)} />
                <Kpi label="To the selling way" value={inr(x.score.causes.selling_way)} />
              </div>
            )}
            {x.autopilot && (
              <div className="tiny muted">Autopilot: {num(x.autopilot.flown_weeks)} weeks flown · forecast {x.autopilot.forecast_pct >= 0 ? '+' : ''}{num(x.autopilot.forecast_pct, 0)}% against the expected travellers
                {' '}· price estimate {num(x.autopilot.price_estimate, 2)} against {num(x.autopilot.price_truth, 2)}</div>
            )}
            {x.score && x.score.more_seats > 0 && <div className="tiny muted">With seats to spare the market would have paid {inr(x.score.more_seats)} more · {num(x.score.wanted)} wanted {num(x.score.seats)} seats</div>}
            {curve.some((v) => v != null) && <>
              <Lines n={curve.length} yMax={Math.max(x.seats_economy, ...curve.map((v) => v ?? 0), 1)} fmt={(v) => num(v)} label="Economy seats sold by weeks out" series={[{ color: '#0B7A69', pts: curve }]} />
              <Lines n={fares.length} yMax={Math.max(...fares.map((v) => v ?? 0), 1)} fmt={(v) => inr(v)} label="Saver fare by weeks out" series={[{ color: '#13201E', pts: fares }]} />
            </>}
            <div className="row tiny muted" style={{ flexWrap: 'wrap', gap: '4px 14px' }}>
              <span>Connecting {num(x.booked.connecting)}</span>
              <span>Turned away {num(x.turned_away)}</span>
              {x.expected_economy != null && <span>Expected by departure {num(x.expected_economy)}</span>}
              {x.flown && <span>No-shows {num(x.flown.no_shows)} · denied {num(x.flown.denied)}</span>}
            </div>
            {hist.length > 0 && <>
              <table className="table fit">
                <thead><tr><th>Weeks out</th><th className="r">Business</th><th className="r">Leisure</th><th className="r">Budget</th><th className="r">Saver</th><th className="r">Rival low</th></tr></thead>
                <tbody>{hist.slice(0, 8).map((h) => (
                  <tr key={h.weeks_out}><td>{h.weeks_out}{h.by_hand ? ' · by hand' : ''}</td><td className="r">{num(h.business)}</td><td className="r">{num(h.leisure)}</td>
                    <td className="r">{num(h.budget)}</td><td className="r">{h.saver == null ? '–' : inr(h.saver)}</td><td className="r">{h.rival_low == null ? '–' : inr(h.rival_low)}</td></tr>))}</tbody>
              </table>
              <div className="tiny muted">Booked each week of selling · {num(hist.length)} {hist.length === 1 ? 'week' : 'weeks'} kept</div>
            </>}
            {hist.some((h) => h.fares?.length) && <>
              <table className="table expect" data-fares>
                <thead><tr><th className="r">Saver</th><th className="r">Seats</th><th className="r">Flexi</th><th className="r">Seats</th><th className="r">Other</th><th className="r">Taken</th></tr></thead>
                <tbody>{hist.slice(0, 4).flatMap((h) => (!h.fares?.length ? [] : [
                  <tr key={`w${h.weeks_out}`} data-fares-week><td colSpan={6} className="tiny muted">{h.weeks_out} {h.weeks_out === 1 ? 'week' : 'weeks'} out</td></tr>,
                  ...h.fares.map((f, i) => (
                    <tr key={`${h.weeks_out}-${i}`} data-fare-line><td className="r">{f.saver == null ? '–' : num(f.saver)}</td><td className="r">{whole(f.saver_seats)}</td>
                      <td className="r">{num(f.flexi)}</td><td className="r">{whole(f.flexi_seats)}</td><td className="r">{whole(f.business_seats + f.connecting)}</td><td className="r">{inr(f.money)}</td></tr>)),
                ]))}</tbody>
              </table>
              <div className="tiny muted">Which fare sold how many seats · a line for each fare inside a week of selling · Other: business cabin and connecting</div>
            </>}
            {hand.length > 0 && <div className="row" style={{ flexWrap: 'wrap' }}>{hand.map(([k, v]) => <Badge key={k} tone="accent">By hand: {k.replace(/_/g, ' ')} {String(v)}</Badge>)}</div>}
          </div>
        );
      })}
    </div>
  );
}
