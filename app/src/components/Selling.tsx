// Selling ahead (migration 0019): how a route sells (its strategy), its seats on sale for the next 26 weeks, and what
// rivals did on its market. The engine sets every fare from the strategy; players choose the strategy only.
import { useMemo, useState } from 'react';
import { call } from '../lib/api';
import { useGame, useMarketsFrom, useMarketWatch, useNetPlans, usePosOptions, useRivals, useRoutePlans, useRoutes, useRouteWeeks, useSectorInsights, useSellWhere, useStrategies, useWorldAirlines } from '../lib/data';
import { clock, pairKey } from '../lib/game';
import { BAND_LABEL, bandOf, practice, practiceInput, routeIndex, SHAPE_LABEL, shapeOf, verdict } from '../lib/insights';
import { demandWeek, seatsDwarf } from '../lib/derive';
import { currentWeek, inr, money, num, pct, perDollar, realTime, weekLabel } from '../lib/format';
import type { MarketMove, PosKey, PosOption, Route, RouteWeek, StrategyKey } from '../lib/types';
import { useAction } from './toast';
import { Badge, Button, Loading, Seg } from './ui';
import { Choices } from './Choices';
import { useNavigate } from 'react-router-dom';

const sold = (w: RouteWeek) => w.bk_be + w.bk_l + w.bk_u + w.bk_b;
const seats = (w: RouteWeek) => w.seats_e + w.seats_b;

export function marketShape(n: number) {
  return n <= 1 ? 'Monopoly' : n === 2 ? 'Duopoly' : n <= 4 ? 'Oligopoly' : 'Crowded';
}

/** The route's strategy, the fares it gives now, and a line on no-shows here. */
export function StrategyCard({ route }: { route: Route }) {
  const { world, airline, ref } = useGame();
  const net = useRoutes();
  const markets = useMarketsFrom([route.origin, route.dest]);
  const rivals = useRivals([route.origin, route.dest]);
  const plans = useRoutePlans();
  const strategies = useStrategies();
  const weeks = useRouteWeeks(route.id);
  const { run, busy } = useAction();
  const nav = useNavigate();
  const [pick, setPick] = useState<StrategyKey | null>(null);
  const now = plans.data?.[route.id] ?? 'balanced';
  const chosen = pick ?? now;
  const wk = currentWeek(world);
  const on = (weeks.data ?? []).filter((w) => w.flown_e == null && w.week >= wk);
  const at = (n: number) => on.find((w) => w.week === wk + n)?.price_e;
  const flown = (weeks.data ?? []).filter((w) => w.flown_e != null);
  const booked = flown.reduce((s, w) => s + sold(w), 0);
  const noShows = flown.reduce((s, w) => s + (w.noshow ?? 0), 0);
  // 0049: denied counts every traveller sold who did not fly; comp only those bumped by overbooking (the rest were on flights cut)
  const bumped = flown.reduce((s, w) => s + (w.comp ?? 0), 0);
  const cut = flown.reduce((s, w) => s + Math.max(0, (w.denied ?? 0) - (w.comp ?? 0)), 0);
  // what each way of selling would do on this route now: one practice flight week against today's rivals
  const m = markets.data?.[pairKey(route.origin, route.dest)];
  const expect = useMemo(() => {
    if (!m || !strategies.data || !rivals.data) return null;
    const input = practiceInput(m, rivals.data[pairKey(route.origin, route.dest)] ?? [], airline.id, world.demand_scale, world.game_day + 1, ref.param, 1, world.fare_index ?? 1);
    return Object.fromEntries(strategies.data.map((s) => [s.key, practice(s, input)]));
  }, [m, strategies.data, rivals.data, route.origin, route.dest, airline.id, world.demand_scale, world.game_day, ref.param]);
  // 0026: where an international route sells its tickets, for the chosen way of selling
  const pos = usePosOptions();
  const sellWhere = useSellWhere();
  const [where, setWhere] = useState<PosKey | null>(null);
  const whereNow = sellWhere.data?.[route.id] ?? 'india';
  const whereSel = where ?? whereNow;
  const fxRef = Number(ref.param.fx_ref_inr_usd ?? 90);
  const posRows = useMemo(() => {
    const s = strategies.data?.find((x) => x.key === chosen);
    if (!m?.intl || !pos.data || !s || !rivals.data) return null;
    const input = practiceInput(m, rivals.data[pairKey(route.origin, route.dest)] ?? [], airline.id, world.demand_scale, world.game_day + 1, ref.param, 1, world.fare_index ?? 1);
    return pos.data.map((o: PosOption) => {
      const r = practice(s, { ...input, posBonus: Number(o.util_bonus) });
      const take = r.revenue * (1 + Number(o.usd_share) * (world.fx_inr_usd / fxRef - 1));
      const team = take * Number(o.sales_cost_share);
      return { o, load: r.load, team, net: take - team, weak: r.revenue * Number(o.usd_share) * 0.1 * world.fx_inr_usd / fxRef };
    });
  }, [m, pos.data, strategies.data, chosen, rivals.data, route.origin, route.dest, airline.id, world.demand_scale, world.game_day, world.fx_inr_usd, world.fare_index, ref.param, fxRef]);
  const whereRow = posRows?.find((x) => x.o.key === whereSel);
  const short = (o: PosOption) => ({ india: 'India', both: 'Both', abroad: 'Abroad' } as Record<string, string>)[o.key] ?? o.name;
  const lc = (t: string) => t.charAt(0).toLowerCase() + t.slice(1);
  const others = (net.data?.routes ?? []).filter((r) => r.id !== route.id && (plans.data?.[r.id] ?? 'balanced') !== chosen);
  const chosenName = strategies.data?.find((s) => s.key === chosen)?.name ?? chosen;
  const next = clock(world).nextInSec;
  const soon = next != null ? `, in about ${realTime(next)}` : '';
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>How it sells</h2></div>
      {world.rm === 'v2' ? (
        <div className="row" style={{ gap: 8, alignItems: 'center' }}>
          <p className="small" style={{ margin: 0, flex: 1 }}>The engine prices this route with your network stance, <b>{strategies.data?.find((s) => s.key === now)?.name ?? 'Balanced'}</b>.</p>
          <Button size="sm" kind="secondary" onClick={() => nav('/network')}>Change</Button>
        </div>
      ) : !strategies.data || !plans.data ? <Loading h={80} /> : (
        <Choices label="How this route sells" items={strategies.data.map((s) => ({ key: s.key, name: s.name, blurb: s.blurb }))} now={now} pick={chosen ?? undefined} onPick={(k) => setPick(k as StrategyKey)} />
      )}
      {world.rm !== 'v2' && expect && strategies.data && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="tiny muted">Expect on this route, for one flight week each way</div>
          <table className="table expect">
            <thead><tr><th>Way</th><th className="r">Seats sold</th><th className="r">Average fare</th><th className="r">Takings</th></tr></thead>
            <tbody>
              {strategies.data.map((s) => {
                const r = expect[s.key];
                return (
                  <tr key={s.key} className={chosen === s.key ? 'me' : ''}>
                    <td>{s.name}</td><td className="r num">{pct(r.load)}</td><td className="r num">{r.sold >= 1 ? inr(r.fare) : '–'}</td><td className="r num">{inr(r.revenue)}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          <p className="tiny muted">A practice run against today's rivals and demand: economy only, no no-shows, no festivals. A guide, not a promise.</p>
        </div>
      )}
      {world.rm !== 'v2' && <Button block disabled={chosen === now} busy={busy === 'plan'} onClick={() => run('plan', () => call('set_strategy', {
        p_airline: airline.id, p_route: route.id, p_strategy: chosen,
      }), `Saved. Fares switch to ${chosenName} when next week's selling starts${soon}.`).then(() => setPick(null))}>Sell this way</Button>}
      {world.rm !== 'v2' && others.length > 0 && (
        <Button block kind="secondary" busy={busy === 'plan-all'} onClick={() => run('plan-all', async () => {
          for (const r of [...others, route]) await call('set_strategy', { p_airline: airline.id, p_route: r.id, p_strategy: chosen });
        }, `Saved. All your routes switch to ${chosenName} when next week's selling starts${soon}.`).then(() => setPick(null))}>Use {chosenName} on all my routes</Button>
      )}
      {posRows && whereRow && (
        <div className="stack" style={{ gap: 6, borderTop: '1px solid var(--line)', paddingTop: 10 }}>
          <div className="row" style={{ justifyContent: 'space-between', alignItems: 'baseline' }}><h3>Where you sell tickets</h3><span className="tiny muted">international route</span></div>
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
          <p className="tiny muted" style={{ margin: 0 }}>For one flight week each way, selling {chosenName.toLowerCase()}{money.pegged ? '' : `, with ${money.word} at ${perDollar(world.fx_inr_usd)} a dollar`}.
            {!money.pegged && <>{' '}{pct(Number(whereRow.o.usd_share))} of these tickets are priced in dollars: if {money.word} weakens 10%, they bring {inr(whereRow.weak)} more a week; if it strengthens, as much less.</>}</p>
          <Button block kind="secondary" disabled={whereSel === whereNow} busy={busy === 'pos'} onClick={() => run('pos', () => call('set_sell_where', {
            p_airline: airline.id, p_route: route.id, p_where: whereSel,
          }), `Saved. Tickets sell ${lc(whereRow.o.name)} from next week's selling${soon}; the sales team's cost follows the takings.`).then(() => setWhere(null))}>
            {whereSel === whereNow ? `Selling ${lc(whereRow.o.name)} now` : `Sell ${lc(whereRow.o.name)}`}</Button>
        </div>
      )}
      {on.length > 0 && (
        <div className="kv small">
          <span>Economy fare on sale for this week</span><span>{at(0) != null ? inr(at(0)!) : '–'}</span>
          <span>for 4 weeks ahead</span><span>{at(4) != null ? inr(at(4)!) : '–'}</span>
          <span>for 12 weeks ahead</span><span>{at(12) != null ? inr(at(12)!) : '–'}</span>
        </div>
      )}
      {world.rm === 'v2' ? (
        <p className="tiny muted">A change applies when the next week's selling starts, to every flight week still on sale. Tickets already sold keep their price. Each flight week sells a slice of seats at each fare: as seats go faster than the travellers still to come would need, the fare steps up, and when they go slower it steps down, every day. Saver closes near departure; Flexi sells to the end.</p>
      ) : (
        <p className="tiny muted">A change of strategy applies when the next week's selling starts: from then every flight still on sale is priced the new way. Tickets already sold keep their price. Fares move every week with how the flights sell and how close they are, and seats are sold a little beyond the cabin to cover passengers who do not turn up.</p>
      )}
      {booked > 0 && (
        <p className="tiny muted">On this route lately: {pct(noShows / booked, 1)} of bookings did not turn up{bumped >= 0.5 ? `; ${num(Math.round(2 * bumped))} could not board an overbooked flight and were compensated` : ''}{cut >= 0.5 ? `; ${num(Math.round(2 * cut))} were on flights you cut and were refunded` : ''}.</p>
      )}
      {/* refactor, merge D: the route's pricing strategy, where it sells and network selling in one card */}
      <NetworkCard route={route} flat />
    </div>
  );
}

/** How full each of the next 26 flight weeks already is. */
export function SeatsOnSale({ route }: { route: Route }) {
  const { world } = useGame();
  const weeks = useRouteWeeks(route.id);
  const wk = currentWeek(world);
  const [sel, setSel] = useState<number | null>(null);
  if (weeks.isLoading) return <div className="card"><Loading h={100} /></div>;
  const on = (weeks.data ?? []).filter((w) => w.flown_e == null && w.week >= wk).slice(0, 26);
  const firstWeek = Math.floor((route.first_flight_day - 1) / 7) + 1;
  const pick = on.find((w) => w.week === sel) ?? on[0];
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Seats on sale</h2><span className="small muted">next 26 weeks</span></div>
      {on.length === 0 ? (
        <p className="small muted">Nothing on sale yet. Flights go on sale 26 weeks ahead once an aircraft is on the route{firstWeek > wk ? `; the first flight is in week ${firstWeek}` : ''}.</p>
      ) : (
        <>
          <div className="weeks-strip" aria-label="Share of seats sold for each flight week">
            {Array.from({ length: 26 }, (_, i) => wk + i).map((w) => {
              const x = on.find((y) => y.week === w);
              const f = x && seats(x) > 0 ? Math.min(1, sold(x) / seats(x)) : 0;
              return (
                <button key={w} type="button" className={`wk${f >= 0.98 ? ' full' : ''}${pick?.week === w ? ' sel' : ''}`} title={`Week ${w}: ${pct(f)} sold`}
                  onClick={() => x && setSel(w)} aria-label={`Week ${w}, ${pct(f)} sold`}>
                  <i style={{ height: `${Math.round(f * 100)}%` }} />
                </button>
              );
            })}
          </div>
          <div className="weeks-axis"><span>Week {wk}</span><span>Week {wk + 25}</span></div>
          {pick && (
            <div className="kv small">
              <span>{weekLabel(pick.week, world.start_date)}</span><span />
              <span>Sold, each way</span><span>{num(Math.round(sold(pick)))} of {num(seats(pick))} seats · {pct(seats(pick) ? sold(pick) / seats(pick) : 0)}</span>
              <span>Seats left</span><span>{num(Math.max(0, Math.round(seats(pick) - sold(pick))))}</span>
              <span>Sold in the latest week</span><span>{num(Math.round(pick.sold_wk))}</span>
              <span>Economy fare now</span><span>{pick.price_e != null ? inr(pick.price_e) : '–'}{pick.price_b != null ? ` · business ${inr(pick.price_b)}` : ''}</span>
            </div>
          )}
        </>
      )}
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
  const { world, ref } = useGame();
  const weeks = useRouteWeeks(route.id);
  const mk = useMarketsFrom([route.origin]);
  const want = demandWeek(mk.data?.[pairKey(route.origin, route.dest)], world.demand_scale);
  const flown = (weeks.data ?? []).filter((w) => w.flown_e != null).sort((a, b) => b.week - a.week).slice(0, 6);
  if (!flown.length) return null;
  const w0 = flown[0];
  const v0 = verdict(w0);
  const tr = Math.max(1, w0.trips);
  const pf = { seats: Math.round(v0.seats / tr), flown: Math.round(v0.flown / tr), turned: Math.round(v0.turned / tr) };
  const empty = Math.max(0, pf.seats - pf.flown);
  const story = v0.kind === 'full'
    ? `Seats went cheap early, so about ${num(pf.turned)} travellers a flight found none left. Late travellers pay the most: higher fares earlier, such as Top fares, would have kept seats for them.`
    : v0.kind === 'empty' && seatsDwarf(v0.seats, want)
      ? `Only about ${num(want)} travellers a week each way want to fly ${ref.airport[route.origin]?.city ?? route.origin}–${ref.airport[route.dest]?.city ?? route.dest}, with every airline, and you offered ${num(v0.seats)} seats. No fare fills that: fly fewer flights, use a smaller aircraft, or move the aircraft to a busier route.`
    : v0.kind === 'empty'
      ? `Fares stayed high while the flights sold slowly, so about ${num(empty)} seats a flight flew empty. An empty seat earns nothing once the plane leaves: lower fares earlier, such as Fill every seat, would have filled some. So would fewer flights or a smaller aircraft.`
      : 'About right: few empty seats and few travellers turned away. A good flight sits between the two mistakes.';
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
      <p className="small">{story}</p>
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
    </div>
  );
}

/** How this route compares with routes like it in the world (What works where), by strategy. */
export function RouteAudit({ route, km, intl, refFare, airlines }: { route: Route; km: number; intl: boolean; refFare: number; airlines: number }) {
  const ins = useSectorInsights();
  const weeks = useRouteWeeks(route.id);
  const plans = useRoutePlans();
  const strategies = useStrategies();
  const band = bandOf({ km, intl });
  const shape = shapeOf(airlines);
  const cells = (ins.data ?? []).filter((x) => x.band === band && x.shape === shape).sort((a, b) => b.rev_index - a.rev_index);
  const mine = routeIndex((weeks.data ?? []).filter((w) => w.flown_e != null), refFare);
  const myStrat = plans.data?.[route.id] ?? 'balanced';
  const name = (k: string) => strategies.data?.find((s) => s.key === k)?.name ?? k;
  const best = cells[0];
  return (
    <div className="card stack">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>How it compares</h2><span className="small muted">last 13 weeks</span></div>
      <p className="small muted">{BAND_LABEL[band]} routes where {shape === 'alone' ? 'one airline flies' : SHAPE_LABEL[shape].toLowerCase() + ' fly'}, across the world, by how they sell. Revenue per seat at this route's reference fare.</p>
      {cells.length === 0 ? <p className="small">Not enough routes like this yet: a way of selling shows once three routes use it.</p> : (
        <table className="table">
          <tbody>
            {cells.map((c) => (
              <tr key={c.strategy}>
                <td className={c === best ? 'cell-best' : ''}>{name(c.strategy)}<div className="tiny muted">{c.routes} routes</div></td>
                <td className="r">{inr(c.rev_index * refFare)} a seat</td>
                <td className="r muted">{pct(c.load)} full</td>
              </tr>
            ))}
            {mine && (
              <tr className="me"><td><strong>This route</strong><div className="tiny muted">{name(myStrat)}</div></td>
                <td className="r">{inr(mine.rev_index * refFare)} a seat</td><td className="r muted">{pct(mine.load)} full</td></tr>
            )}
          </tbody>
        </table>
      )}
      {best && mine && best.strategy !== myStrat && best.rev_index > mine.rev_index * 1.05 && (
        <p className="small">Routes like this earned {pct(best.rev_index / mine.rev_index - 1)} more per seat with {name(best.strategy)}. Worth a try.</p>
      )}
      <div className="row"><a className="small" href="#/insights">What works where</a><span className="faint">·</span><a className="small" href={`#/practice?route=${route.id}`}>Practise this route week by week</a></div>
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
