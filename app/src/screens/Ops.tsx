// Ops (migration 0023): what flying costs against the industry, the decisions worth a look this week, and the strategies
// for the whole fleet (fuel hedging, dollar hedging from 0026, maintenance, operating style). Every choice shows its cost or
// revenue before and after.
import { useState, type ReactNode } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { call } from '../lib/api';
import { useAirlineDaily, useAirlineOps, useCostBenchmarks, useFleet, useGame, useMaintPlans, useOpStyles, useOpsPreview, useRoutes } from '../lib/data';
import { Cap, fxRefOf, gameDate, inr, money, num, pct, perDollar, perKg, plural, unit, weekOf } from '../lib/format';
import type { AirlineDaily, OpsPreview } from '../lib/types';
import { CrewCard } from '../components/PilotsCard';
import { useAction } from '../components/toast';
import { Badge, Button, Loading, PageHeader } from '../components/ui';

// ---------- cost lines ----------
const LINES: { key: string; name: string; color: string; lever: string; to?: string; usd?: boolean; of: (d: AirlineDaily) => number }[] = [
  { key: 'fuel', name: 'Fuel', color: '#0E7C70', lever: 'Fuel hedging · operating style', to: '/ops/hedging?show=fuel', of: (d) => d.c_fuel },
  { key: 'aircraft', name: 'Aircraft', color: '#4FA59A', lever: 'Lease or buy, in Get aircraft · insurance included', to: '/market', usd: true, of: (d) => d.c_rent + d.c_depr + Number(d.c_insurance ?? 0) },
  { key: 'maintenance', name: 'Maintenance', color: '#9AD0C7', lever: 'Maintenance strategy', to: '/ops/maintenance', usd: true, of: (d) => d.c_maint },
  { key: 'crew', name: 'Crew', color: '#1E5AA8', lever: 'Hired for you · operating style', to: '/ops/style', of: (d) => d.c_crew },
  { key: 'airports', name: 'Airports and slots', color: '#7FA7DD', lever: 'Set by your routes', to: '/network', of: (d) => d.c_airport + d.c_slots },
  { key: 'sales', name: 'Sales and service', color: '#F0A04B', lever: 'Extras and marketing', to: '/extras', of: (d) => d.c_dist + d.c_marketing },
  { key: 'office', name: 'Head office', color: '#98A2B3', lever: 'Grows with your fleet up to 20 aircraft, then spreads over more seats', of: (d) => d.c_overhead },
];

export const sum = (xs: AirlineDaily[], f: (d: AirlineDaily) => number) => xs.reduce((s, d) => s + f(d), 0);

/** 13 weeks of a bill (fuel, or dollar costs in rupees) under a hedged share h if prices move by s from today's: the hedged
 *  part at the price a hedge locks, as a multiple of today's (0033: the price expected in 13 weeks, premium included). */
export const hedgeBill = (fuelWeek: number, h: number, s: number, lock: number) => 13 * fuelWeek * ((1 - h) * (1 + s) + h * lock);

/** what a hedge bought now locks, as a multiple of today's price */
export const fuelLock = (p: OpsPreview) => (p.fuel_lock && p.fuel_price ? p.fuel_lock / p.fuel_price : 1 + p.hedge_premium);

export const usdLock = (p: OpsPreview) => (p.usd.lock && p.usd.rate ? p.usd.lock / p.usd.rate : 1 + p.usd.premium);

export interface Decision { key: string; tone: 'warn' | 'info'; tag: string; title: string; body: ReactNode; to?: string; action?: { label: string; run: () => void; busy?: boolean }; alt?: string }

/** The few decisions worth a look this week: a fuel shock, a cheaper maintenance strategy, a run of groundings, schedules
 *  that no longer fit. Each comes with what it changes in rupees. */
export function useOpsDecisions(): Decision[] {
  const { world, airline, ref } = useGame();
  const pv = useOpsPreview();
  const plans = useMaintPlans();
  const styles = useOpStyles();
  const daily = useAirlineDaily(28);
  const { run, busy } = useAction();
  const p = pv.data;
  if (!p || !plans.data || !styles.data || world.status === 'ended') return [];
  const out: Decision[] = [];
  const step = Number(ref.param.hedge_step ?? 0.25), max = Number(ref.param.hedge_max ?? 0.75);
  const shock = world.fuel_walk ? world.fuel_inr_kg / world.fuel_walk - 1 : 0;
  const cur = p.styles.find((s) => s.key === p.style);
  if (shock >= 0.1 && p.hedge_share < max - 1e-9 && cur && cur.fuel_week > 0) {
    const next = Math.min(max, p.hedge_share + step);
    const b = (h: number, s: number) => inr(hedgeBill(cur.fuel_week, h, s, fuelLock(p)));
    out.push({ key: 'fuel', tone: 'warn', tag: 'Fuel', title: `Fuel is ${pct(shock)} above normal`,
      body: <>
        <p className="small">You hedge {pct(p.hedge_share)}. Hedging more now locks {perKg(p.fuel_lock ?? p.fuel_price)} a kg for fuel 13 weeks ahead: the price expected then, as shocks fade, plus the premium. It pays if the shock lasts and costs if it ends sooner.</p>
        <div className="kv small" style={{ marginTop: 6 }}>
          <span>13 weeks of fuel, if prices stay</span><span>{b(p.hedge_share, 0)} at {pct(p.hedge_share)} · {b(next, 0)} at {pct(next)}</span>
          <span>if they rise 20% more</span><span>{b(p.hedge_share, 0.2)} · {b(next, 0.2)}</span>
        </div>
      </>,
      action: { label: `Hedge ${pct(next)}`, busy: busy === 'd-hedge',
        run: () => run('d-hedge', () => call('set_hedge', { p_airline: airline.id, p_share: next }), `You now hedge ${pct(next)} of each week's fuel.`) },
      alt: `Keep ${pct(p.hedge_share)}` });
  }
  const now = p.plans.find((x) => x.key === p.plan);
  const better = p.plans.filter((x) => x.key !== p.plan && x.key !== 'lean' && now && x.cost_week < now.cost_week * 0.95
    && x.groundings_qtr <= now.groundings_qtr).sort((a, b) => a.cost_week - b.cost_week)[0];
  // 0026: the rupee well off Rs 90 and dollar costs to protect
  const fxRef = Number(p.usd?.ref ?? 90), weak = world.fx_inr_usd / fxRef - 1;
  const usdWeek = (p.usd?.week_usd ?? 0) * world.fx_inr_usd;
  if (p.usd && weak >= 0.05 && p.usd.share < p.usd.max - 1e-9 && usdWeek > 0) {
    const next = Math.min(p.usd.max, p.usd.share + p.usd.step);
    const b = (h: number, s: number) => inr(hedgeBill(usdWeek, h, s, usdLock(p)));
    out.push({ key: 'usd', tone: 'warn', tag: 'Currency', title: `${Cap(money.word)} is ${pct(weak)} weaker than ${perDollar(fxRef, money.indian ? 0 : 2)} a dollar`,
      body: <>
        <p className="small">Your dollar costs (aircraft, maintenance, dollar loans) are about {inr(usdWeek)} a week, and you hedge {pct(p.usd.share)}. Hedging more locks today's rate for 13 weeks, starting in 13 weeks: it pays if {money.word} weakens further and costs if it recovers.</p>
        <div className="kv small" style={{ marginTop: 6 }}>
          <span>13 weeks of dollars, if {money.word} stays</span><span>{b(p.usd.share, 0)} at {pct(p.usd.share)} · {b(next, 0)} at {pct(next)}</span>
          <span>if it weakens 5% more</span><span>{b(p.usd.share, 0.05)} · {b(next, 0.05)}</span>
        </div>
      </>,
      action: { label: `Hedge ${pct(next)}`, busy: busy === 'd-usd',
        run: () => run('d-usd', () => call('set_usd_hedge', { p_airline: airline.id, p_share: next }), `You now hedge ${pct(next)} of each week's dollars.`) },
      alt: `Keep ${pct(p.usd.share)}` });
  }
  if (now && better && !p.plan_next && p.day >= p.locked_until) {
    const name = plans.data.find((x) => x.key === better.key)?.name ?? better.key;
    out.push({ key: 'maint', tone: 'info', tag: 'Maintenance', title: p.aircraft >= 40 && better.key === 'hangar' ? `Your fleet passed 40 aircraft` : `${name} would cost less`,
      body: <p className="small">{name} would cost about {inr(now.cost_week - better.cost_week)} a week less than {plans.data.find((x) => x.key === p.plan)?.name.toLowerCase()}
        {better.setup_inr > 0 ? `: ${inr(better.setup_inr)} to set up, open in ${better.setup_weeks} weeks` : ''}.</p>,
      to: '/ops/maintenance' });
  }
  const days = (daily.data ?? []).filter((d) => d.game_day > world.game_day - 28);
  const grounded = sum(days, (d) => d.groundings);
  const expected = (now?.groundings_qtr ?? 0) * (28 / 91);
  if (grounded >= 3 && grounded >= 1.5 * expected && p.plan !== 'contract') {
    out.push({ key: 'ground', tone: 'warn', tag: 'Maintenance', title: `${plural(grounded, 'grounding')} in 4 weeks`,
      body: <p className="small">More than your maintenance strategy should give. A flight-hour contract cuts groundings by 30%; an idle aircraft at the same base covers one.</p>,
      to: '/ops/maintenance' });
  }
  if (cur && cur.over > 0) {
    out.push({ key: 'over', tone: 'warn', tag: 'Operating style', title: `${plural(cur.over, 'aircraft', 'aircraft')} no longer fit their schedules`,
      body: <p className="small">With {styles.data.find((x) => x.key === p.style)?.name.toLowerCase()} turns they need more hours than they have, so they fly late. Trim their round trips, or change the style.</p>,
      to: '/fleet' });
  }
  return out;
}

export function Ops() {
  const { world, airline, ref } = useGame();
  const daily = useAirlineDaily(28);
  const bench = useCostBenchmarks();
  const ops = useAirlineOps();
  const plans = useMaintPlans();
  const styles = useOpStyles();
  const fleet = useFleet();
  const net = useRoutes();
  const decisions = useOpsDecisions();
  const [hidden, setHidden] = useState<string[]>([]);
  const nav = useNavigate();

  const days = (daily.data ?? []).filter((d) => d.game_day > world.game_day - 28);
  const ask = sum(days, (d) => d.ask);
  const mine = Object.fromEntries(LINES.map((l) => [l.key, ask > 0 ? sum(days, l.of) / ask : null]));
  const ind = Object.fromEntries((bench.data ?? []).map((b) => [b.line, Number(b.median_inr_ask)]));
  const total = ask > 0 ? LINES.reduce((s, l) => s + (mine[l.key] ?? 0), 0) : null;
  const indTotal = LINES.every((l) => ind[l.key] != null) ? LINES.reduce((s, l) => s + ind[l.key], 0) : null;
  const scale = Math.max(total ?? 0, indTotal ?? 0) || 1;
  const nAirlines = bench.data?.[0]?.airlines;

  const fl = fleet.data ?? [];
  const wet = fl.filter((a) => a.terms?.holding === 'wet').length;
  const flyingIds = new Set((net.data?.rotations ?? []).map((r) => r.aircraft_id));
  const lastWeek = days.filter((d) => d.game_day > world.game_day - 7);
  const hedgeWeek = sum(lastWeek, (d) => d.hedge_inr);
  const usdHedgeWeek = sum(lastWeek, (d) => d.usd_hedge_inr ?? 0);
  // 0026: the share of costs paid in dollars, and what the rupee's move against the reference rate added over 4 weeks
  const allCost = sum(days, (d) => LINES.reduce((s, l) => s + l.of(d), 0) + d.c_interest);
  const usdCost = sum(days, (d) => d.usd_cost_inr ?? 0);
  const fxEffect = sum(days, (d) => d.fx_effect_inr ?? 0);
  const qStart = (gameDate(world.game_day).quarter - 1) * 91 + (gameDate(world.game_day).year - 1) * 364;
  const groundQ = sum((daily.data ?? []).filter((d) => d.game_day > qStart), (d) => d.groundings);
  const o = ops.data;
  const planName = (k?: string | null) => plans.data?.find((x) => x.key === k)?.name ?? '–';
  const styleName = (k?: string | null) => styles.data?.find((x) => x.key === k)?.name ?? '–';
  const shown = decisions.filter((d) => !hidden.includes(d.key));

  return (
    <div className="stack-lg">
      <PageHeader title="Ops" sub={`${plural(fl.length, 'aircraft', 'aircraft')} · what flying costs, and how you run it`} />

      <section className="stack">
        <h2>Decisions this week {shown.length > 0 && <Badge tone="warn">{shown.length}</Badge>}</h2>
        {shown.length === 0 ? <div className="card small muted">Nothing needs a decision. Your strategies are below.</div> : shown.map((d) => (
          <div key={d.key} className={`card ${d.tone} stack`} style={{ gap: 6 }}>
            <div className="row" style={{ justifyContent: 'space-between', alignItems: 'flex-start' }}><h3>{d.title}</h3><Badge tone={d.tone}>{d.tag}</Badge></div>
            {d.body}
            <div className="row wrap">
              {d.action && <Button size="sm" busy={d.action.busy} onClick={d.action.run}>{d.action.label}</Button>}
              {d.alt && <Button size="sm" kind="secondary" onClick={() => setHidden([...hidden, d.key])}>{d.alt}</Button>}
              {d.to && <Button size="sm" kind="secondary" onClick={() => nav(d.to!)}>Open</Button>}
            </div>
          </div>
        ))}
      </section>

      <div className="split">
        <div className="stack-lg">
          <div className="card stack">
            <div className="card-title" style={{ marginBottom: 0 }}><h2>CASK</h2><span className="small muted">cost per seat-km, last 4 weeks</span></div>
            {daily.isLoading ? <Loading h={120} /> : total == null ? (
              <p className="small muted">No flights yet. Once you fly, each cost line shows here against the industry.</p>
            ) : (
              <>
                <div className="row" style={{ gap: 20, alignItems: 'baseline' }}>
                  <div><div className="tiny muted">You</div><div className="kpi-s" style={{ fontSize: 24 }}>{unit(total, 2)}</div></div>
                  {indTotal != null && <div><div className="tiny muted">Industry median</div><div className="kpi-s muted" style={{ fontSize: 24 }}>{unit(indTotal, 2)}</div></div>}
                  {indTotal != null && <span className={`small strong ${total > indTotal ? 'bad-ink' : 'good'}`}>{pct(Math.abs(total / indTotal - 1))} {total > indTotal ? 'above' : 'below'}</span>}
                </div>
                {/* 0049: CASK ex-fuel, the costs an airline controls */}
                <div className="row" style={{ gap: 20, alignItems: 'baseline' }}>
                  <div><div className="tiny muted">CASK ex-fuel</div><div className="strong num">{unit(total - (mine.fuel ?? 0), 2)}</div></div>
                  {indTotal != null && <div><div className="tiny muted">Industry</div><div className="strong num muted">{unit(indTotal - (ind.fuel ?? 0), 2)}</div></div>}
                  <span className="tiny muted grow">Without fuel: the costs you control.</span>
                </div>
                <div className="cost-bars" aria-label="Cost per seat-km by line, you against the industry">
                  <span className="tiny muted">You</span>
                  <div className="cost-bar">{LINES.map((l) => <i key={l.key} style={{ width: `${(100 * (mine[l.key] ?? 0)) / scale}%`, background: l.color }} />)}</div>
                  {indTotal != null && <>
                    <span className="tiny muted">Industry</span>
                    <div className="cost-bar">{LINES.map((l) => <i key={l.key} style={{ width: `${(100 * (ind[l.key] ?? 0)) / scale}%`, background: l.color }} />)}</div>
                  </>}
                </div>
                <div className="list">
                  {LINES.map((l) => {
                    const v = mine[l.key] ?? 0, i = ind[l.key];
                    const d = i != null ? v - i : null;
                    const row = (
                      <>
                        <span className="swatch" style={{ background: l.color }} />
                        <span className="grow"><span className="strong small">{l.name}</span>{l.usd && <span className="usd-tag" title="Paid in dollars">$</span>}<span className="tiny muted" style={{ display: 'block' }}>{l.lever}</span></span>
                        <span className="small num">{unit(v, 2)}</span>
                        <span className={`tiny strong num ${d == null ? 'muted' : d > 0.005 ? 'bad-ink' : 'good'}`} style={{ minWidth: 44, textAlign: 'right' }}>
                          {d == null ? '' : `${d > 0 ? '+' : d < 0 ? '−' : ''}${Math.abs(d).toFixed(2)}`}</span>
                      </>
                    );
                    return l.to ? <Link key={l.key} to={l.to} className="item link cost-line">{row}</Link> : <div key={l.key} className="item cost-line">{row}</div>;
                  })}
                </div>
                {usdCost > 0 && !money.pegged && (
                  <Link to="/ops/hedging?show=usd" className="fx-strip" aria-label="Currency: open dollar hedging">
                    <div className="fx-head"><span className="small strong">Currency</span><span className="small strong" style={{ color: 'var(--accent)' }}>Hedge ›</span></div>
                    <div><div className="tiny muted">{Cap(money.word.replace(/^the /, ''))}</div><div className="strong num">{perDollar(world.fx_inr_usd)}</div><div className="tiny muted">a dollar</div></div>
                    <div><div className="tiny muted">In dollars</div><div className="strong num">{pct(usdCost / (allCost || 1))}</div><div className="tiny muted">of your costs</div></div>
                    <div><div className="tiny muted">Against {perDollar(fxRefOf(Number(ref.param.fx_ref_inr_usd ?? 90)), money.indian ? 0 : 2)}</div>
                      <div className={`strong num ${fxEffect > 0.5 ? 'bad-ink' : fxEffect < -0.5 ? 'good' : ''}`}>{Math.abs(fxEffect) < 1 ? `±${money.symbol}0` : `${fxEffect > 0 ? '+' : '−'}${inr(Math.abs(fxEffect))}`}</div>
                      <div className="tiny muted">{fxEffect >= 0 ? 'added' : 'saved'} in 4 weeks</div></div>
                    <div className="fx-foot tiny muted">Lines marked $ are paid in dollars; fares are in {money.plural}. {o && o.usd_hedge_share > 0 ? `You hedge ${pct(o.usd_hedge_share)} of each week's dollars.` : 'No dollar hedge.'}</div>
                  </Link>
                )}
                {wet > 0 && <p className="tiny" style={{ margin: 0 }}>{wet === fl.length ? (wet === 1 ? 'Your aircraft is' : 'All your aircraft are') : `${plural(wet, 'aircraft', 'aircraft')} ${wet === 1 ? 'is' : 'are'}`} wet-leased: {wet === 1 ? 'its crew and maintenance are in the rent, so it counts' : 'their crew and maintenance are in the rent, so they count'} under Aircraft.</p>}
                <p className="tiny muted">{Cap(money.plural)} per seat-km flown. {nAirlines ? `Industry: the median of ${nAirlines} airlines, refreshed weekly.` : 'The industry median shows at the end of a week once three airlines fly.'}</p>
              </>
            )}
          </div>
        </div>

        <div className="stack-lg">
          <div className="card flush">
            <div className="card-title" style={{ padding: '14px 16px 0' }}><h2>Your strategies</h2><span className="small muted">for the whole fleet</span></div>
            {!o ? <Loading h={120} /> : (
              <div className="list">
                <Link to="/ops/hedging?show=fuel" className="item link">
                  <div className="grow"><div className="tiny muted">Fuel hedging</div><div className="strong">{o.hedge_share > 0 ? `${pct(o.hedge_share)} of each week's fuel` : 'No hedge'}</div></div>
                  <span className={`small ${hedgeWeek > 0 ? 'good' : hedgeWeek < 0 ? 'bad-ink' : 'muted'}`}>
                    {hedgeWeek > 0 ? `Saved ${inr(hedgeWeek)} last week` : hedgeWeek < 0 ? `Cost ${inr(-hedgeWeek)} last week` : 'No hedge result yet'}</span>
                </Link>
                <Link to="/ops/hedging?show=usd" className="item link">
                  <div className="grow"><div className="tiny muted">Dollar hedging</div><div className="strong">{o.usd_hedge_share > 0 ? `${pct(o.usd_hedge_share)} of each week's dollars` : 'No hedge'}</div></div>
                  <span className={`small ${usdHedgeWeek > 0 ? 'good' : usdHedgeWeek < 0 ? 'bad-ink' : 'muted'}`}>
                    {usdHedgeWeek > 0 ? `Saved ${inr(usdHedgeWeek)} last week` : usdHedgeWeek < 0 ? `Cost ${inr(-usdHedgeWeek)} last week` : 'No hedge result yet'}</span>
                </Link>
                <Link to="/ops/maintenance" className="item link">
                  <div className="grow"><div className="tiny muted">Maintenance</div>
                    <div className="strong">{planName(o.maint_plan)}{o.maint_next ? ` → ${planName(o.maint_next)} from week ${weekOf(o.maint_next_day ?? 1)}` : ''}</div></div>
                  <span className="small muted">{plural(groundQ, 'grounding')} this quarter</span>
                </Link>
                <Link to="/ops/style" className="item link">
                  <div className="grow"><div className="tiny muted">Operating style</div><div className="strong">{styleName(o.op_style)}</div></div>
                  <span className="small muted">On time {pct(airline.otp)}</span>
                </Link>
              </div>
            )}
          </div>
          <CrewCard />
          <Link to="/fleet" className="card link row" style={{ justifyContent: 'space-between' }}>
            <span><span className="strong">Aircraft</span><span className="small muted" style={{ display: 'block' }}>
              {num(fl.filter((a) => a.status === 'active' && flyingIds.has(a.id)).length)} flying · {num(fl.filter((a) => a.status === 'grounded').length)} on the ground · {num(fl.filter((a) => a.status === 'delivering').length)} arriving</span></span>
            <span className="small strong" style={{ color: 'var(--accent)' }}>View all ›</span>
          </Link>
        </div>
      </div>
    </div>
  );
}

export function costChart(p: OpsPreview) {
  // cost a week against fleet size, from this airline's cost per aircraft today
  const n = p.aircraft;
  const P = Object.fromEntries(p.plans.map((x) => [x.key, x]));
  if (n === 0 || !P.payg || !P.contract || !P.hangar || P.payg.cost_week <= 0) return null;
  const per = (k: string) => (P[k].cost_week - P[k].fixed_week) / n;
  const line = (k: string) => (m: number) => per(k) * m + P[k].fixed_week;
  const be = per('payg') > per('hangar') ? P.hangar.fixed_week / (per('payg') - per('hangar')) : null;
  const xMax = Math.max(100, Math.ceil((Math.max(n, be ?? 0) * 1.2) / 10) * 10);
  const yMax = Math.max(line('payg')(xMax), line('contract')(xMax), line('hangar')(xMax)) * 1.05 || 1;
  const X = (m: number) => 34 + (m / xMax) * 296, Y = (v: number) => 150 - (v / yMax) * 140;
  const seg = (k: string) => `${X(0)},${Y(line(k)(0))} ${X(xMax)},${Y(line(k)(xMax))}`;
  return (
    <svg viewBox="0 0 340 176" width="100%" role="img" aria-label={`Maintenance cost a week against fleet size${be ? `: an own hangar becomes cheaper from about ${Math.round(be)} aircraft` : ''}; you have ${n}`}>
      <line x1="34" y1="150" x2="330" y2="150" stroke="var(--line-strong)" />
      <text x="0" y={Y(yMax / 1.05) + 4} fontSize="10" fill="var(--muted)">{inr(yMax / 1.05)}</text>
      <line x1={X(n)} y1="10" x2={X(n)} y2="150" stroke="var(--ink)" strokeDasharray="3 3" />
      <text x={X(n) + 4} y="20" fontSize="10" fill="var(--ink)">You: {n}</text>
      <polyline points={seg('contract')} fill="none" stroke="#1E5AA8" strokeWidth="2.5" />
      <polyline points={seg('payg')} fill="none" stroke="#9AA3B2" strokeWidth="2.5" />
      <polyline points={seg('hangar')} fill="none" stroke="var(--accent)" strokeWidth="2.5" />
      {be != null && be < xMax && <><circle cx={X(be)} cy={Y(line('payg')(be))} r="4" fill="var(--card)" stroke="var(--accent)" strokeWidth="2" />
        <text x={X(be) - 30} y={Y(line('payg')(be)) + 18} fontSize="10" fill="var(--accent)">break-even: {Math.round(be)}</text></>}
      <text x="34" y="164" fontSize="10" fill="var(--muted)">0</text>
      <text x="306" y="164" fontSize="10" fill="var(--muted)">{xMax}</text>
      <text x="290" y="175" fontSize="10" fill="var(--muted)">aircraft</text>
    </svg>
  );
}
