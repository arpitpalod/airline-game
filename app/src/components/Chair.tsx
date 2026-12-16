// The CEO's chair for one market, its first three parts (migration 0060, spec 14.48; section 21): capacity first, then
// the score of the last four flown flight weeks, then where the gap went, by cause. Revenue and RASK only; a headline
// and a line, nothing to read up on (principle 9). Then the price test (0063), the flight weeks, their picture and the call.
import { useEffect, useMemo, useState } from 'react';
import { call } from '../lib/api';
import { useChair, useChairPicture, useChairWeeks, useConnOptions, useGame, useNetPlans, usePriceTest, useRoutes } from '../lib/data';
import { calDate, inr, num, pct, plural, unit, weekStart } from '../lib/format';
import type { ChairWeek, ConnOption, ConnQuote, LeverQuote, Route } from '../lib/types';
import { AutopilotCard } from './Autopilot';
import { Choices } from './Choices';
import { CurveChart } from './Rm';
import { useAction } from './toast';
import { Bar, Button, Kpi, Loading, Stepper } from './ui';

const CAUSES: { key: 'forecast' | 'price' | 'rivals' | 'ways'; name: string }[] = [
  { key: 'forecast', name: 'Forecast' },
  { key: 'price', name: 'Price sensitivity' },
  { key: 'rivals', name: 'Rival fares' },
  { key: 'ways', name: 'Selling way' },
];

export function ChairCeo({ route }: { route: Route }) {
  const c = useChair(route.id);
  const pt = usePriceTest(route.id).data;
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
  // the fares autopilot tried out count with the selling way, on the flight weeks that sold under them (0063, 0064)
  const tested = !!pt && pt.start_week != null && pt.end_week != null && d.week_from != null && d.week_to != null
    && d.week_to >= pt.start_week && d.week_from < pt.end_week + pt.near_weeks;
  const rows = CAUSES.map((x) => ({ ...x, name: x.key === 'ways' && tested ? 'Trying out fares, selling way' : x.name, amount: Math.max(0, d.why[x.key]) })).filter((x) => x.amount >= 1 && x.amount >= gap * 0.005)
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

      {route.status === 'open' && <ConnectionsCard route={route} />}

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

      {route.status === 'open' && <AutopilotCard route={route} />}
      {route.status === 'open' && <ChairWeeksCards route={route} />}
    </>
  );
}

/** Who gets the seat? (migration 0069, spec 14.57): the chair's second card. A route's connections as four named
 *  settings. Where another of the airline's routes through one of its two airports sells connections, the engine works
 *  out, when asked, what each setting brings over the next four flight weeks, and a setting is chosen only from those
 *  figures (principle 10). The rule behind each bar: that setting's ticket money on this route and on the airline's
 *  other routes together, less the same for the setting in force. */
export function ConnectionsCard({ route }: { route: Route }) {
  const { airline } = useGame();
  const net = useRoutes();
  const plans = useNetPlans();
  const opts = useConnOptions();
  const { run, busy } = useAction();
  const [pick, setPick] = useState<string | null>(null);
  const [quote, setQuote] = useState<{ data?: ConnQuote; error?: string; busy?: boolean } | null>(null);
  const plan = plans.data?.[route.id];
  if (!plan || !opts.data) return null;
  const ends = [route.origin, route.dest], through = ends.join(' or ');
  const partners = (net.data?.routes ?? []).filter((r) => r.id !== route.id && r.status === 'open' && (ends.includes(r.origin) || ends.includes(r.dest)));
  const partnersOn = partners.filter((r) => plans.data?.[r.id]?.network);
  const now = opts.data.find((o) => o.network === plan.network && (!o.network || (o.conn_pct === plan.conn_pct && o.conn_share === plan.conn_share)))?.key;
  const qd = quote?.data && !quote.data.none ? quote.data : null;
  const rowOf = (k?: string | null) => qd?.options?.find((x) => x.key === k);
  const base = rowOf(now) ?? rowOf('nonstop');
  const baseName = opts.data.find((o) => o.key === base?.key)?.name;
  const span = Math.max(1, ...(qd?.options ?? []).map((x) => Math.abs(x.total - (base?.total ?? 0))));
  const chosen = opts.data.find((o) => o.key === pick && o.key !== now), row = rowOf(chosen?.key);
  // every setting sells the four weeks alike (no connecting traveller to win or lose): one line says so, no bars
  const flat = !!qd?.options?.length && qd.options.every((x) => x.total === qd.options![0].total && x.connecting === qd.options![0].connecting);
  // nothing to work out while no partner sells connections, or no connection over the route is short enough
  const idle = partnersOn.length === 0 || !!quote?.data?.none;
  const ask = async () => {
    setQuote({ busy: true });
    try { setQuote({ data: await call<ConnQuote>('connection_quote', { p_airline: airline.id, p_route: route.id }) }); }
    catch (e) { setQuote({ error: (e as Error).message }); }
  };
  const choose = (o: ConnOption) => run('conn', () => call('set_network', { p_airline: airline.id, p_route: route.id, p_on: o.network,
    p_pct: o.conn_pct ?? plan.conn_pct, p_share: o.conn_share ?? plan.conn_share }), `${o.name}, from next week's selling`).then(() => { setPick(null); setQuote(null); });
  return (
    <div className="card stack" data-chair="connections">
      <div className="card-title" style={{ marginBottom: 0 }}><h2>Who gets the seat?</h2><span className="small muted">connections through {through}</span></div>
      {partners.length === 0 ? <p className="small muted" style={{ margin: 0 }} data-conn-none>Needs another of your routes through {through}</p> : (
        <>
          <Choices label="Connections" now={now} pick={pick ?? now} onPick={setPick} items={opts.data.map((o) => {
            const r = rowOf(o.key), diff = r && base ? r.total - base.total : null;
            return { key: o.key, name: o.name, blurb: (
              <>{o.line}{r && diff != null && !flat && o.key !== base?.key && (
                <>
                  <div className="dbar" aria-hidden><i className={diff >= 0 ? 'up' : 'down'} style={{ width: `${(50 * Math.abs(diff)) / span}%` }} /></div>
                  <div className={`small ${diff > 0 ? 'good' : diff < 0 ? 'bad-ink' : 'muted'}`} data-conn-diff={o.key}>{signed(diff, inr)} · {num(r.connecting)} connecting</div>
                </>
              )}</>
            ) };
          })} />
          {quote?.busy && <Loading h={48} />}
          {quote?.error && <p className="small bad-ink">{quote.error}</p>}
          {qd?.weeks && <p className="tiny muted" data-conn-rule>Weeks {qd.weeks[0]} to {qd.weeks[1]} · against {baseName} · travellers as autopilot expects</p>}
          {flat && <p className="small muted" style={{ margin: 0 }} data-conn-flat>No setting changes what these weeks earn</p>}
          {row && base && chosen && !flat && (
            <>
              <div className="grid2" data-conn-quote>
                <Kpi label="This route" value={signed(row.route - base.route, inr)} tone={row.route > base.route ? 'good' : row.route < base.route ? 'bad' : undefined}
                  note={qd?.ask ? `RASK ${signed((row.route - base.route) / qd.ask, (v) => unit(v, 2))}` : undefined} />
                <Kpi label="Your other routes" value={signed(row.others - base.others, inr)} tone={row.others > base.others ? 'good' : row.others < base.others ? 'bad' : undefined} />
              </div>
              <p className="small" style={{ margin: 0 }} data-conn-away>Turned away here: {num(row.turned_away)} · {num(base.turned_away)} on {baseName}</p>
            </>
          )}
          {idle && <p className="small muted" style={{ margin: 0 }} data-conn-idle>{partnersOn.length === 0
            ? `Brings nothing until another route through ${through} sells connections too`
            : quote?.data?.wait ? 'Nothing flies here in the next four weeks' : 'No connection over this route is short enough to sell'}</p>}
          <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
            {idle || qd ? <Button busy={busy === 'conn'} disabled={!chosen} onClick={() => chosen && choose(chosen)}>{chosen ? `Choose ${chosen.name}` : 'Choose a setting'}</Button>
              : <Button busy={!!quote?.busy} onClick={ask}>See what each brings</Button>}
          </div>
          <p className="tiny muted">Acts from next week</p>
        </>
      )}
    </div>
  );
}

const signed = (x: number, f: (v: number) => string) => `${x > 0 ? '+' : x < 0 ? '−' : ''}${f(Math.abs(x))}`;
const signedPct = (p: number) => `${p > 0 ? '+' : p < 0 ? '−' : ''}${Math.abs(p)}%`;
const SHOWN = 15;   // three rows of the calendar before "The whole year"

/** The flight weeks on a calendar (several picked at once), their picture, and the call: the forecast for them moved by
 *  hand, with the money both ways worked out by the engine before it is set (0061, spec 14.49). */
function ChairWeeksCards({ route }: { route: Route }) {
  const { airline, world } = useGame();
  const q = useChairWeeks(route.id);
  const d = q.data;
  const [sel, setSel] = useState<number[]>([]);
  const [pctSet, setPctSet] = useState(0);
  const [touched, setTouched] = useState(false);
  const [all, setAll] = useState(false);
  const { run, busy } = useAction();

  const weeks = d?.weeks ?? [];
  const byWeek = useMemo(() => new Map(weeks.map((w) => [w.week, w])), [weeks]);
  const flagged = weeks.filter((w) => w.kind);
  // the first run of neighbouring weeks flagged for the same reason
  const first = useMemo(() => {
    const out: ChairWeek[] = [];
    for (const w of flagged) {
      if (out.length === 0 || (w.week === out[out.length - 1].week + 1 && w.kind === out[0].kind && out.length < 12)) out.push(w);
      else break;
    }
    return out.map((w) => w.week);
  }, [flagged]);
  const chosen = sel.map((w) => byWeek.get(w)).filter((w): w is ChairWeek => !!w);
  const seats = chosen.reduce((a, w) => a + w.seats, 0), sold = chosen.reduce((a, w) => a + w.sold, 0);
  const usualSeats = chosen.every((w) => w.usual != null) ? chosen.reduce((a, w) => a + (w.usual ?? 0) * w.seats, 0) : null;
  const kind = chosen.length > 0 && chosen.every((w) => w.kind === chosen[0].kind) ? chosen[0].kind : null;
  const hand = chosen.length > 0 && chosen.every((w) => w.pct === chosen[0].pct) ? chosen[0].pct : null;
  const anyHand = chosen.some((w) => w.pct != null);
  // where the stepper starts: what the bookings suggest, in steps of ten and no further than 30 either way (early on a
  // few bookings are a large share of the usual few; the player steps further by hand)
  const suggest = () => {
    if (hand != null) return hand;
    const pace = usualSeats && usualSeats > 0 ? Math.round(((sold / usualSeats) - 1) * 10) * 10 : 0;
    const p = Math.max(-30, Math.min(30, pace));
    return p !== 0 ? p : kind === 'behind' ? -10 : 10;
  };
  useEffect(() => { if (!touched && sel.length === 0 && first.length > 0) setSel(first); }, [first.join(','), touched]);   // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { setPctSet(sel.length > 0 ? suggest() : 0); }, [sel.join(',')]);   // eslint-disable-line react-hooks/exhaustive-deps

  const pic = useChairPicture(route.id, sel);
  const moved = pctSet !== 0 && pctSet !== hand;
  // The money both ways is four runs of the engine, so it is worked out when asked for, once per choice, and a setting
  // can only be made from a quote that is on the card (principle 10).
  const key = `${sel.join(',')}|${pctSet}`;
  const [quote, setQuote] = useState<{ key: string; data?: LeverQuote; error?: string; busy?: boolean } | null>(null);
  const ask = async () => {
    setQuote({ key, busy: true });
    try {
      const data = await call<LeverQuote>('lever_quote', { p_airline: airline.id, p_route: route.id, p_weeks: sel, p_pct: pctSet });
      setQuote((x) => (x && x.key === key ? { key, data } : x));
    } catch (e) {
      setQuote((x) => (x && x.key === key ? { key, error: (e as Error).message } : x));
    }
  };
  if (!d || d.pricing === 'list' || weeks.length === 0) return null;

  const toggle = (w: number) => { setTouched(true); setSel((s) => (s.includes(w) ? s.filter((x) => x !== w) : s.length >= 12 ? s : [...s, w].sort((a, b) => a - b))); };
  const shown = all ? weeks : weeks.filter((w, i) => i < SHOWN || sel.includes(w.week));
  const months: { label: string; weeks: ChairWeek[] }[] = [];
  for (const w of shown) {
    const c = calDate(weekStart(w.week), world.start_date);
    const label = `${c.m} ${c.y}`;
    if (months.length === 0 || months[months.length - 1].label !== label) months.push({ label, weeks: [] });
    months[months.length - 1].weeks.push(w);
  }
  const name = sel.length === 1 ? `Week ${sel[0]}` : sel[sel.length - 1] - sel[0] === sel.length - 1 ? `Weeks ${sel[0]} to ${sel[sel.length - 1]}` : plural(sel.length, 'week');
  const out = chosen.length > 0 ? chosen[0].n : 0;
  const soFar: (number | null)[] = Array(52).fill(null), usual: (number | null)[] = Array(52).fill(null);
  for (const p of pic.data ?? []) if (p.n >= 0 && p.n < 52) soFar[p.n] = p.share;
  for (const u of d.usual) if (u.n >= 0 && u.n < 52) usual[u.n] = u.share;
  // 0082: the average fare paid for these flight weeks so far (ticket money over travellers), and in the latest week of selling
  const paid = (pic.data ?? []).filter((p) => (p.booked ?? 0) >= 0.5);
  const paidMoney = paid.reduce((s, p) => s + (p.money ?? 0), 0), paidSeats = paid.reduce((s, p) => s + (p.booked ?? 0), 0);
  const latest = paid.length > 1 ? paid.reduce((a, b) => (b.n < a.n ? b : a)) : null;
  const up = pctSet > 0;
  const mine = quote && quote.key === key ? quote : null;
  const qd = mine?.data;
  const good = qd ? qd.as_set.set - qd.as_set.hold : null, bad = qd ? qd.as_expected.set - qd.as_expected.hold : null;
  const labelGood = up ? (kind === 'ahead' || kind === 'sold_out_early' ? 'If the pace holds' : 'If that many more come') : kind === 'behind' ? 'If bookings stay slow' : 'If that many fewer come';
  const labelBad = kind === 'ahead' || kind === 'sold_out_early' ? (up ? 'If it fades' : 'If they come as usual') : kind === 'behind' ? (up ? 'If they come as usual' : 'If they catch up') : 'If they come as usual';
  const set = (p: number) => run('forecast', () => call('set_forecast', { p_airline: airline.id, p_route: route.id, p_weeks: sel, p_pct: p }),
    p === 0 ? `${name}: back on autopilot` : `${name}: forecast ${signedPct(p)} from the next week of selling`);

  return (
    <>
      <div className="card stack" data-chair="weeks">
        <div className="card-title" style={{ marginBottom: 0 }}><h2>Flight weeks</h2>
          <span className="small muted" data-chair-flagged>{flagged.length > 0 ? `${num(flagged.length)} worth a look` : 'on sale'}</span></div>
        <div className="rm-cal">
          {months.map((m) => (
            <div key={m.label} className="rm-month">
              <div className="tiny muted">{m.label}</div>
              <div className="rm-cells">
                {m.weeks.map((w) => {
                  const f = w.seats > 0 ? Math.min(1, w.sold / w.seats) : 0;
                  const on = sel.includes(w.week);
                  return (
                    <button key={w.week} type="button" data-chair-week={w.week} aria-pressed={on}
                      className={`rm-cell${f >= 0.98 ? ' full' : ''}${on ? ' on' : ''}${w.kind ? ' look' : ''}`} onClick={() => toggle(w.week)}
                      aria-label={`Week ${w.week}, ${pct(f)} sold${w.kind ? ', worth a look' : ''}${w.pct != null ? `, forecast ${signedPct(w.pct)} by hand` : ''}`}>
                      <span className="tiny muted">Wk {w.week}</span>
                      <span className="small num"><b>{pct(f)}</b></span>
                      <span className="tiny num">{w.pct != null ? signedPct(w.pct) : w.kind ? 'look' : '\u00a0'}</span>
                      <i style={{ width: `${Math.round(f * 100)}%` }} />
                    </button>
                  );
                })}
              </div>
            </div>
          ))}
        </div>
        {weeks.length > SHOWN && <Button kind="ghost" size="sm" onClick={() => setAll(!all)}>{all ? 'Fewer weeks' : 'The whole year'}</Button>}
      </div>

      {chosen.length > 0 && (
        <div className="card stack" data-chair="picture">
          <div className="card-title" style={{ marginBottom: 0 }}><h2>{name}</h2><span className="small muted">{plural(out, 'week')} out</span></div>
          <CurveChart label={`${name}: seats sold by weeks before departure`} max={1} fmt={(v) => pct(v)}
            series={[{ name: 'So far', v: soFar }, { name: 'Usual', v: usual, dash: '4 3', color: 'var(--muted)' }]} />
          <p className="small" data-chair-pace>{pct(seats > 0 ? sold / seats : 0)} sold{usualSeats != null && seats > 0 ? ` · usually ${pct(usualSeats / seats)} by now` : ''}</p>
          {paidSeats >= 1 && (
            <p className="small" data-chair-fare>Average fare {inr(paidMoney / paidSeats)}{latest?.fare != null ? ` · ${inr(latest.fare)} in the latest week` : ''}</p>
          )}
        </div>
      )}

      {chosen.length > 0 && (
        <div className="card accent stack" data-chair="call">
          <h2>{kind === 'behind' ? 'Lower the forecast for these weeks?' : kind ? 'Raise the forecast for these weeks?' : 'Forecast for these weeks'}</h2>
          <div className="row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
            <Stepper value={pctSet} onChange={setPctSet} step={10} min={-50} max={100} format={signedPct} label="forecast" />
            {hand != null && <span className="small muted" data-chair-hand>Set by hand: {signedPct(hand)}</span>}
          </div>
          {moved && (mine?.busy ? <Loading h={64} /> : mine?.error ? <p className="small bad-ink">{mine.error}</p> : qd && good != null && bad != null && (
            <div className="grid2" data-chair-quote>
              <Kpi label={labelGood} value={signed(good, inr)} tone={good > 0 ? 'good' : good < 0 ? 'bad' : undefined}
                note={qd.ask > 0 ? `RASK ${signed(good / qd.ask, (v) => unit(v, 2))}` : undefined} />
              <Kpi label={labelBad} value={signed(bad, inr)} tone={bad > 0 ? 'good' : bad < 0 ? 'bad' : undefined}
                note={qd.ask > 0 ? `RASK ${signed(bad / qd.ask, (v) => unit(v, 2))}` : undefined} />
            </div>
          ))}
          <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
            {qd ? <Button busy={busy === 'forecast'} disabled={!moved} onClick={() => set(pctSet)}>{up ? 'Raise it' : 'Lower it'}</Button>
              : <Button busy={!!mine?.busy} disabled={!moved} onClick={ask}>See both ways</Button>}
            <Button kind="ghost" onClick={() => { setTouched(true); setSel([]); }}>Hold</Button>
            {anyHand && <Button kind="ghost" busy={busy === 'forecast'} onClick={() => set(0)}>Back to autopilot</Button>}
          </div>
          <p className="tiny muted">Acts from next week</p>
          {!!d?.calls?.n && <p className="tiny muted" data-chair-calls>Your forecasts here so far: {d.calls.closer} of {d.calls.n} closer than autopilot's</p>}
        </div>
      )}
    </>
  );
}
