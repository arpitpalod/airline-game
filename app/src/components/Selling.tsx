// A route's selling cards: where an international route sells its tickets, what rivals did on its market and its last
// flights (connections are the chair's second card, components/Chair.tsx). Fares are autopilot's or the price list's; the way of selling, overbooking and Saver
// closing are the whole airline's (components/Rm.tsx).
import { useMemo, useState } from 'react';
import { call } from '../lib/api';
import { useGame, useMarketsFrom, useMarketWatch, usePosOptions, useRivals, useRoutePlans, useRouteWeeks, useSellWhere, useStrategies, useWorldAirlines } from '../lib/data';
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
  // 0082: the average fare paid, ticket money over travellers booked (a connecting traveller counts with this route's part)
  const fare = (w: RouteWeek) => (sold(w) >= 1 ? (w.rev_e + w.rev_b) / sold(w) : null);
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
          {fare(w0) != null && <div data-last-fare><div className="tiny muted">Average fare</div><div className="kpi-s">{inr(fare(w0)!)}</div></div>}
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
              <span className="small"><span className="faint num">Wk {w.week}</span> · {num(Math.round(v.flown))} flew of {num(v.seats)} seats{fare(w) != null ? ` · fare ${inr(fare(w)!)}` : ''}</span>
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
