// A route's selling cards: where an international route sells its tickets, what rivals did on its market, its last
// flights, and connections over it. Fares are autopilot's or the price list's; the way of selling, overbooking and Saver
// closing are the whole airline's (components/Rm.tsx).
import { useMemo, useState } from 'react';
import { call } from '../lib/api';
import { useGame, useMarketsFrom, useMarketWatch, useNetPlans, usePosOptions, useRivals, useRoutePlans, useRoutes, useRouteWeeks, useSellWhere, useStrategies, useWorldAirlines } from '../lib/data';
import { clock, pairKey } from '../lib/game';
import { practice, practiceInput, verdict } from '../lib/insights';
import { inr, money, num, pct, perDollar, realTime } from '../lib/format';
import type { MarketMove, PosKey, PosOption, Route, RouteWeek } from '../lib/types';
import { useAction } from './toast';
import { Badge, Button, Seg } from './ui';

const sold = (w: RouteWeek) => w.bk_be + w.bk_l + w.bk_u + w.bk_b;

export function marketShape(n: number) {
  return n <= 1 ? 'Monopoly' : n === 2 ? 'Duopoly' : n <= 4 ? 'Oligopoly' : 'Crowded';
}

/** Where an international route sells its tickets (0026), with what each choice brings for one flight week. */
export function SellWhereCard({ route }: { route: Route }) {
  const { world, airline, ref } = useGame();
  const markets = useMarketsFrom([route.origin, route.dest]);
  const rivals = useRivals([route.origin, route.dest]);
  const plans = useRoutePlans();
  const strategies = useStrategies();
  const pos = usePosOptions();
  const sellWhere = useSellWhere();
  const { run, busy } = useAction();
  const [where, setWhere] = useState<PosKey | null>(null);
  const m = markets.data?.[pairKey(route.origin, route.dest)];
  const way = plans.data?.[route.id] ?? 'balanced';   // the airline's way of selling (0067: a route has none of its own)
  const whereNow = sellWhere.data?.[route.id] ?? 'india';
  const whereSel = where ?? whereNow;
  const fxRef = Number(ref.param.fx_ref_inr_usd ?? 90);
  const posRows = useMemo(() => {
    const s = strategies.data?.find((x) => x.key === way);
    if (!m?.intl || !pos.data || !s || !rivals.data) return null;
    const input = practiceInput(m, rivals.data[pairKey(route.origin, route.dest)] ?? [], airline.id, world.demand_scale, world.game_day + 1, ref.param, 1, world.fare_index ?? 1);
    return pos.data.map((o: PosOption) => {
      const r = practice(s, { ...input, posBonus: Number(o.util_bonus) });
      const take = r.revenue * (1 + Number(o.usd_share) * (world.fx_inr_usd / fxRef - 1));
      const team = take * Number(o.sales_cost_share);
      return { o, load: r.load, team, net: take - team, weak: r.revenue * Number(o.usd_share) * 0.1 * world.fx_inr_usd / fxRef };
    });
  }, [m, pos.data, strategies.data, way, rivals.data, route.origin, route.dest, airline.id, world.demand_scale, world.game_day, world.fx_inr_usd, world.fare_index, ref.param, fxRef]);
  const whereRow = posRows?.find((x) => x.o.key === whereSel);
  if (!posRows || !whereRow) return null;
  const short = (o: PosOption) => ({ india: 'India', both: 'Both', abroad: 'Abroad' } as Record<string, string>)[o.key] ?? o.name;
  const lc = (t: string) => t.charAt(0).toLowerCase() + t.slice(1);
  const next = clock(world).nextInSec;
  const soon = next != null ? `, in about ${realTime(next)}` : '';
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Where you sell tickets</h2><span className="small muted">international route</span></div>
      <Seg block value={whereSel} onChange={setWhere} options={posRows.map((x) => ({ value: x.o.key, label: short(x.o) }))} />
      <p className="tiny muted" style={{ margin: 0 }}>{whereRow.o.blurb}</p>
      <table className="table expect">
        <thead><tr><th>Where</th><th className="r">Seats sold</th><th className="r">Sales team abroad</th><th className="r">Takings after</th></tr></thead>
        <tbody>
          {posRows.map((x) => (
            <tr key={x.o.key} className={whereSel === x.o.key ? 'me' : ''}>
              <td>{short(x.o)}</td><td className="r num">{pct(x.load)}</td><td className="r num">{x.team >= 1 ? inr(x.team) : '–'}</td><td className="r num">{inr(x.net)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <p className="tiny muted" style={{ margin: 0 }}>For one flight week each way{money.pegged ? '' : `, with ${money.word} at ${perDollar(world.fx_inr_usd)} a dollar`}.
        {!money.pegged && <>{' '}{pct(Number(whereRow.o.usd_share))} of these tickets are priced in dollars: if {money.word} weakens 10%, they bring {inr(whereRow.weak)} more a week; if it strengthens, as much less.</>}</p>
      <Button block kind="secondary" disabled={whereSel === whereNow} busy={busy === 'pos'} onClick={() => run('pos', () => call('set_sell_where', {
        p_airline: airline.id, p_route: route.id, p_where: whereSel,
      }), `Saved. Tickets sell ${lc(whereRow.o.name)} from next week's selling${soon}; the sales team's cost follows the takings.`).then(() => setWhere(null))}>
        {whereSel === whereNow ? `Selling ${lc(whereRow.o.name)} now` : `Sell ${lc(whereRow.o.name)}`}</Button>
    </div>
  );
}

const moveText = (m: MarketMove) => {
  switch (m.kind) {
    case 'enter': return 'started flying here';
    case 'leave': return 'stopped flying here';
    case 'fare_up': return `raised fares, ${inr(m.old_value ?? 0)} → ${inr(m.new_value ?? 0)}`;
    case 'fare_down': return `cut fares, ${inr(m.old_value ?? 0)} → ${inr(m.new_value ?? 0)}`;
    case 'more_flights': return `added flights, ${num(m.old_value ?? 0)} → ${num(m.new_value ?? 0)} a week`;
    case 'fewer_flights': return `cut flights, ${num(m.old_value ?? 0)} → ${num(m.new_value ?? 0)} a week`;
  }
};

/** The market's shape and what rivals did lately, week by week. */
export function MarketMoves({ route, airlines }: { route: Route; airlines: number }) {
  const { airline } = useGame();
  const mw = useMarketWatch(route.origin, route.dest);
  const all = useWorldAirlines();
  const name = (id: string) => (id === airline.id ? 'You' : all.data?.find((a) => a.id === id)?.name ?? 'An airline');
  const moves = mw.data?.moves ?? [];
  return (
    <div style={{ padding: '0 16px 14px' }} className="stack">
      <div className="row" style={{ gap: 8 }}>
        <Badge tone={airlines <= 1 ? 'good' : airlines >= 5 ? 'warn' : 'info'}>{marketShape(airlines)}</Badge>
        <span className="small muted">{airlines <= 1 ? 'Nobody else flies it' : `${airlines} airlines fly it`}</span>
      </div>
      {moves.length > 0 && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="tiny muted">Recent moves</div>
          {moves.slice(0, 8).map((m) => (
            <div key={m.id} className="small"><span className="faint num" style={{ display: 'inline-block', width: 52 }}>Wk {m.week}</span>{name(m.airline_id)} {moveText(m)}</div>
          ))}
        </div>
      )}
    </div>
  );
}

/** A cabin seen from above, one square a seat, six abreast: filled seats in the accent colour. */
function SeatMap({ seats, filled }: { seats: number; filled: number }) {
  const cap = 252;
  const n = Math.min(seats, cap);
  const f = seats > cap ? Math.round((filled / seats) * cap) : filled;
  const cells = [];
  let k = 0;
  for (let r = 0; r < Math.ceil(n / 6); r++) {
    for (let c = 0; c < 7; c++) {
      if (c === 3) { cells.push(<i key={`${r}-${c}`} className="aisle" />); continue; }
      const i = k++;
      cells.push(<i key={`${r}-${c}`} className={i >= n ? 'none' : i < f ? 'on' : ''} />);
    }
  }
  return <div className="seatmap" aria-hidden>{cells}</div>;
}

/** The last flown weeks in plain words: a typical flight of the latest week as a seat map with its story, then each week. */
export function LastFlights({ route }: { route: Route }) {
  const weeks = useRouteWeeks(route.id);
  const flown = (weeks.data ?? []).filter((w) => w.flown_e != null).sort((a, b) => b.week - a.week).slice(0, 6);
  if (!flown.length) return null;
  const w0 = flown[0];
  const v0 = verdict(w0);
  const tr = Math.max(1, w0.trips);
  const pf = { seats: Math.round(v0.seats / tr), flown: Math.round(v0.flown / tr), turned: Math.round(v0.turned / tr) };
  const empty = Math.max(0, pf.seats - pf.flown);
  const booked = flown.reduce((s, w) => s + sold(w), 0);
  const noShows = flown.reduce((s, w) => s + (w.noshow ?? 0), 0);
  // 0049: denied counts every traveller sold who did not fly; comp only those bumped by overbooking (the rest were on flights cut)
  const bumped = flown.reduce((s, w) => s + (w.comp ?? 0), 0);
  const cut = flown.reduce((s, w) => s + Math.max(0, (w.denied ?? 0) - (w.comp ?? 0)), 0);
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Last flights</h2><span className="small muted">each way</span></div>
      <div className="row" style={{ justifyContent: 'space-between' }}>
        <span className="small strong">A typical flight in week {w0.week}</span>
        <Badge tone={v0.kind === 'full' ? 'warn' : v0.kind === 'empty' ? 'bad' : 'good'}>{v0.kind === 'full' ? 'Too full' : v0.kind === 'empty' ? 'Too empty' : 'About right'}</Badge>
      </div>
      <div className="row" style={{ gap: 16, alignItems: 'center' }}>
        <SeatMap seats={pf.seats} filled={pf.flown} />
        <div className="stack" style={{ gap: 8 }}>
          <div><div className="tiny muted">Seats filled</div><div className="kpi-s">{num(pf.flown)} of {num(pf.seats)}</div></div>
          <div><div className="tiny muted">Empty seats</div><div className="kpi-s">{num(empty)}</div></div>
          <div><div className="tiny muted">Turned away</div><div className="kpi-s">{num(pf.turned)}</div></div>
        </div>
      </div>
      <div className="tiny muted">Week by week</div>
      <div className="legend"><span><i style={{ background: 'var(--accent)' }} />flew</span><span><i style={{ background: 'var(--line-strong)' }} />seats empty</span><span><i style={{ background: 'var(--warn-ink)' }} />wanted a seat, none left</span></div>
      {flown.map((w) => {
        const v = verdict(w);
        const tot = Math.max(1, v.seats + v.turned);
        return (
          <div key={w.week} className="stack" style={{ gap: 4 }}>
            <div className="row" style={{ justifyContent: 'space-between' }}>
              <span className="small"><span className="faint num">Wk {w.week}</span> · {num(Math.round(v.flown))} flew of {num(v.seats)} seats</span>
              <Badge tone={v.kind === 'full' ? 'warn' : v.kind === 'empty' ? 'bad' : 'good'}>{v.kind === 'full' ? 'Too full' : v.kind === 'empty' ? 'Too empty' : 'About right'}</Badge>
            </div>
            <div className="fbar" aria-label={`${num(Math.round(v.flown))} flew, ${num(Math.round(v.empty))} seats empty, ${num(Math.round(v.turned))} turned away`}>
              <div className="f" style={{ width: `${(100 * v.flown) / tot}%` }} />
              <div className="e" style={{ width: `${(100 * v.empty) / tot}%` }} />
              <div className="t" style={{ width: `${(100 * v.turned) / tot}%` }} />
            </div>
          </div>
        );
      })}
      {booked > 0 && (
        <p className="tiny muted" style={{ margin: 0 }}>In these weeks {pct(noShows / booked, 1)} of bookings did not turn up{bumped >= 0.5 ? `; ${num(Math.round(2 * bumped))} could not board an overbooked flight and were compensated` : ''}{cut >= 0.5 ? `; ${num(Math.round(2 * cut))} were on flights you cut and were refunded` : ''}.</p>
      )}
    </div>
  );
}

/** Network selling (0039): whether the route also sells connections through its two airports, the share of its own
 * fare a connection pays it, and how many of its seats connections may take. */
export function NetworkCard({ route, flat }: { route: Route; flat?: boolean }) {
  const { airline } = useGame();
  const net = useRoutes();
  const plans = useNetPlans();
  const weeks = useRouteWeeks(route.id);
  const { run, busy } = useAction();
  const [onSel, setOn] = useState<boolean | null>(null);
  const [pctSel, setPct] = useState<number | null>(null);
  const [shareSel, setShare] = useState<number | null>(null);
  const now = plans.data?.[route.id];
  if (!now) return null;
  const isOn = onSel ?? now.network, p = pctSel ?? now.conn_pct, s = shareSel ?? now.conn_share;
  const changed = isOn !== now.network || p !== now.conn_pct || s !== now.conn_share;
  const ends = [route.origin, route.dest];
  const partners = (net.data?.routes ?? []).filter((r) => r.id !== route.id && (ends.includes(r.origin) || ends.includes(r.dest)));
  const partnersOn = partners.filter((r) => plans.data?.[r.id]?.network);
  const flown = (weeks.data ?? []).filter((w) => w.flown_e != null).slice(-13);
  const add = (f: (w: RouteWeek) => number) => flown.reduce((x, w) => x + f(w), 0);
  const cx = add((w) => Number(w.bk_cx ?? 0) + Number(w.bk_cxb ?? 0)), rev = add((w) => Number(w.rev_cx ?? 0));
  const disp = add((w) => Number(w.disp ?? 0)), pax = add(sold);
  const econ = add((w) => w.bk_be + w.bk_l + w.bk_u), fare = econ > 0 ? add((w) => Number(w.rev_e)) / econ : 0;
  const reset = () => { setOn(null); setPct(null); setShare(null); };
  return (
    <div className={flat ? 'stack' : 'card stack'} style={flat ? { borderTop: '1px solid var(--line)', paddingTop: 14 } : undefined}>
      <div className="card-title" style={{ marginBottom: 0 }}>{flat ? <h3>Network selling</h3> : <h2>Network selling</h2>}<span className="small muted">connections through {ends.join(' or ')}</span></div>
      <Seg block value={isOn ? 'on' : 'off'} onChange={(v) => setOn(v === 'on')}
        options={[{ value: 'off', label: 'Nonstop only' }, { value: 'on', label: 'Also connections' }]} />
      {isOn && (
        <>
          <div className="field">
            <label>A connection pays this route</label>
            <Seg block value={String(p)} onChange={(v) => setPct(Number(v))}
              options={[0.6, 0.7, 0.8, 0.9, 1].map((x) => ({ value: String(x), label: pct(x) }))} />
          </div>
          <p className="tiny muted" style={{ margin: 0 }}>of this route's own fare that week, cabin by cabin; the connection's fare adds the other route's share of its fare. Lower sells more connections and earns less from each.</p>
          <div className="field">
            <label>Seats open to connections</label>
            <Seg block value={String(s)} onChange={(v) => setShare(Number(v))}
              options={[0, 0.1, 0.3, 0.5, 1].map((x) => ({ value: String(x), label: x === 0 ? 'None' : x === 1 ? 'All' : pct(x) }))} />
          </div>
          <p className="tiny muted" style={{ margin: 0 }}>More seats for connections fill emptier flights; on full flights connections take seats your own travellers would have paid for.</p>
        </>
      )}
      <p className="small" style={{ margin: 0 }}>{partners.length === 0
        ? `None of your other routes touches ${ends.join(' or ')}: a connection needs two of your routes through one airport.`
        : `${partnersOn.length} of your ${partners.length} other routes through ${ends.join(' or ')} sell network-based. Each pair makes a connection when both do, and travellers between their far ends can book it.`}</p>
      {flown.length > 0 && cx + disp > 0 && (
        <div className="kv small">
          <span>Connecting passengers, last {flown.length} weeks</span><span>{num(Math.round(2 * cx))} ({pct(pax > 0 ? cx / pax : 0)})</span>
          <span>This route's part of their fares</span><span>{inr(2 * rev)}</span>
          <span>Own travellers turned away while connections had seats</span><span>{num(Math.round(2 * disp))}{disp * fare >= 1 ? `, about ${inr(2 * disp * fare)}` : ''}</span>
        </div>
      )}
      <Button block disabled={!changed} busy={busy === 'net'} onClick={() => run('net', () => call('set_network', {
        p_airline: airline.id, p_route: route.id, p_on: isOn, p_pct: p, p_share: s,
      }), isOn ? 'Saved. Connections go on sale from next week\'s selling.' : 'Saved. No new connections from next week\'s selling; tickets already sold still fly.').then(reset)}>
        {changed ? 'Save network selling' : isOn ? 'Selling connections now' : 'Selling nonstop only now'}</Button>
    </div>
  );
}
