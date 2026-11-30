// Hedging (0023, 0026; one page since the refactor): fuel and dollars bought weeks ahead at the price expected then.
import { useMemo, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { call } from '../../lib/api';
import { useAirlineDaily, useGame, useOpsPreview } from '../../lib/data';
import { Cap, gameDate, inr, money, pct, perDollar, perKg, usd, weekOf } from '../../lib/format';
import { useAction } from '../../components/toast';
import { Badge, Button, Loading, PageHeader, Seg } from '../../components/ui';
import { Choices } from '../../components/Choices';
import { fuelLock, hedgeBill, sum, usdLock } from '../Ops';

export const signed = (x: number) => (Math.abs(x) < 1 ? `±${money.symbol}0` : `${x > 0 ? '+' : '−'}${inr(Math.abs(x))}`);

export function OpsFuel({ head = true }: { head?: boolean } = {}) {
  const { world, airline, ref } = useGame();
  const pv = useOpsPreview();
  const daily = useAirlineDaily(91);
  const { run, busy } = useAction();
  const [pick, setPick] = useState<number | null>(null);
  const p = pv.data;
  const step = Number(ref.param.hedge_step ?? 0.25), max = Number(ref.param.hedge_max ?? 0.75);
  const options = useMemo(() => Array.from({ length: Math.round(max / step) + 1 }, (_, i) => Math.round(i * step * 100) / 100), [step, max]);
  if (!p) return <div className="stack-lg">{head && <PageHeader title="Fuel hedging" back="/ops" />}<Loading /></div>;
  const share = pick ?? p.hedge_share;
  const cur = p.styles.find((s) => s.key === p.style);
  const fuelWeek = cur?.fuel_week ?? 0;
  const shock = world.fuel_walk ? world.fuel_inr_kg / world.fuel_walk - 1 : 0;
  const days = daily.data ?? [];
  const week = days.filter((d) => d.game_day > world.game_day - 7);
  const qStart = (gameDate(world.game_day).quarter - 1) * 91 + (gameDate(world.game_day).year - 1) * 364;
  const booked = p.hedges.filter((h) => h.share > 0);
  const wNow = weekOf(world.game_day + 1);
  const rows = [[-0.2, 'fall 20%', '#4FA59A'], [0, 'stay', 'var(--accent)'], [0.2, 'rise 20%', '#F0A04B']] as const;
  const bills = rows.map(([s]) => hedgeBill(fuelWeek, share, s, fuelLock(p)));
  const top = Math.max(hedgeBill(fuelWeek, 0, 0.2, fuelLock(p)), hedgeBill(fuelWeek, share, 0.2, fuelLock(p))) || 1;
  const blurb = (h: number) => (h === 0 ? 'Pay the market price every week. Cheapest when fuel falls; shocks hit in full.'
    : h <= 0.25 ? 'Takes the edge off a shock.' : h <= 0.5 ? "Half of each week's fuel bought ahead: steadier costs." : 'Most of the bill fixed 13 weeks ahead. Costly if prices fall.');
  return (
    <div className="stack-lg">
      {head ? <PageHeader title="Fuel hedging" back="/ops" sub={`Buy part of each week's fuel ${p.hedge_lead_weeks} weeks ahead, at the price expected then plus ${pct(p.hedge_premium)}. It evens out shocks, and costs a little when prices fall.`} /> : <p className="small muted">{`Buy part of each week's fuel ${p.hedge_lead_weeks} weeks ahead, at the price expected then plus ${pct(p.hedge_premium)}. It evens out shocks, and costs a little when prices fall.`}</p>}
      <div className="split">
        <div className="stack-lg">
          <div className="card stack" style={{ gap: 8 }}>
            <div className="row" style={{ justifyContent: 'space-between', alignItems: 'baseline' }}>
              <div><div className="tiny muted">Fuel this week</div><div className="kpi-s" style={{ fontSize: 22 }}>{perKg(world.fuel_inr_kg)} a kg</div></div>
              <Badge tone={shock >= 0.1 ? 'warn' : shock <= -0.1 ? 'good' : 'neutral'}>{Math.abs(shock) < 0.02 ? 'normal' : `${pct(Math.abs(shock))} ${shock > 0 ? 'above' : 'below'} normal`}</Badge>
            </div>
            <div className="kv small">
              <span>Fuel charge in fares</span><span>{Math.abs((world.fare_index ?? 1) - 1) < 0.001 ? 'none' : `${(world.fare_index ?? 1) > 1 ? '+' : '−'}${pct(Math.abs((world.fare_index ?? 1) - 1), 1)} on every fare`}</span>
              {p.fuel_lock != null && <><span>A hedge bought now locks</span><span>{perKg(p.fuel_lock)} a kg (expected {perKg(p.fuel_expected ?? 0)}, plus {pct(p.hedge_premium)})</span></>}
              <span>Already bought</span><span>{booked.length ? `weeks ${booked[0].week} to ${booked[booked.length - 1].week}` : 'nothing yet'}</span>
              {booked.length > 0 && <><span>at an average of</span><span>{perKg(booked.reduce((s, h) => s + h.price, 0) / booked.length)} a kg</span></>}
              <span>Hedge result last week</span><span className={sum(week, (d) => d.hedge_inr) >= 0 ? 'good' : 'bad-ink'}>{signed(sum(week, (d) => d.hedge_inr))}</span>
              <span>This quarter</span><span className={sum(days.filter((d) => d.game_day > qStart), (d) => d.hedge_inr) >= 0 ? 'good' : 'bad-ink'}>{signed(sum(days.filter((d) => d.game_day > qStart), (d) => d.hedge_inr))}</span>
            </div>
          </div>
          <h2>How much to hedge</h2>
          <Choices label="How much to hedge" now={String(p.hedge_share)} pick={String(share)} onPick={(k) => setPick(Number(k))}
            items={options.map((h) => ({ key: String(h), name: h === 0 ? 'None' : pct(h), blurb: blurb(h), good_for: '' }))} />
        </div>
        <div className="stack-lg">
          <div className="card stack" style={{ gap: 10 }}>
            <div className="small muted">Fuel for weeks {wNow + p.hedge_lead_weeks} to {wNow + p.hedge_lead_weeks + 12} (the weeks this choice buys) with <strong style={{ color: 'var(--ink)' }}>{share === 0 ? 'no hedge' : `${pct(share)} hedged`}</strong>, if prices then…</div>
            {fuelWeek === 0 ? <p className="small muted">No flights scheduled yet: put aircraft on routes to see your fuel bill.</p> : rows.map(([s, label, c], i) => (
              <div key={s} className="hedge-row">
                <span className="small">{label}</span>
                <div className="hedge-bar"><i style={{ width: `${(100 * bills[i]) / top}%`, background: c }} /></div>
                <span className="small strong num">{inr(bills[i])}</span>
              </div>
            ))}
            {fuelWeek > 0 && <div className="tiny muted">Best to worst case: <strong>{inr(bills[2] - bills[0])}</strong>. More hedging narrows it, for the {pct(p.hedge_premium)} premium.</div>}
          </div>
          <Button block disabled={share === p.hedge_share} busy={busy === 'hedge'} onClick={() => run('hedge', () => call('set_hedge', { p_airline: airline.id, p_share: share }),
            share === 0 ? 'No new hedges from next week. Hedges already bought run off.' : `Hedging ${pct(share)} from next week's purchase: fuel for week ${wNow + p.hedge_lead_weeks} on.`).then(() => setPick(null))}>Hedge this way</Button>
          <p className="tiny muted" style={{ textAlign: 'center' }}>Hedges already bought run off over {p.hedge_lead_weeks} weeks, so a change shows fully after {p.hedge_lead_weeks} weeks.
            Fares follow about a third of a change in fuel cost, a few weeks late: hedging protects the rest.</p>
        </div>
      </div>
    </div>
  );
}

export function OpsDollar({ head = true }: { head?: boolean } = {}) {
  const { world, airline } = useGame();
  const pv = useOpsPreview();
  const daily = useAirlineDaily(91);
  const { run, busy } = useAction();
  const [pick, setPick] = useState<number | null>(null);
  const p = pv.data;
  const u = p?.usd;
  const options = useMemo(() => (u ? Array.from({ length: Math.round(u.max / u.step) + 1 }, (_, i) => Math.round(i * u.step * 100) / 100) : []), [u]);
  if (!p || !u) return <div className="stack-lg">{head && <PageHeader title="Dollar hedging" back="/ops" />}<Loading /></div>;
  const share = pick ?? u.share;
  const fx = world.fx_inr_usd, weak = fx / u.ref - 1;
  const usdWeek = u.week_usd * fx;
  const days = daily.data ?? [];
  const week = days.filter((d) => d.game_day > world.game_day - 7);
  const qStart = (gameDate(world.game_day).quarter - 1) * 91 + (gameDate(world.game_day).year - 1) * 364;
  const quarter = days.filter((d) => d.game_day > qStart);
  const booked = u.bought.filter((h) => h.share > 0);
  const wNow = weekOf(world.game_day + 1);
  const rows = [[-0.05, 'gains 5%', '#4FA59A'], [0, 'stays', 'var(--accent)'], [0.05, 'loses 5%', '#F0A04B'], [0.1, 'loses 10%', '#D9644A']] as const;
  const bills = rows.map(([s]) => hedgeBill(usdWeek, share, s, usdLock(p)));
  const top = Math.max(hedgeBill(usdWeek, 0, 0.1, usdLock(p)), hedgeBill(usdWeek, share, 0.1, usdLock(p))) || 1;
  const blurb = (h: number) => (h === 0 ? `Buy dollars at the going rate every week. Cheapest when ${money.word} strengthens; a fall hits in full.`
    : h <= 0.25 ? 'Takes the edge off a fall.' : h <= 0.5 ? "Half of each week's dollars bought ahead: steadier costs." : 'Most of the dollar bill fixed 13 weeks ahead. Costly if the rupee recovers.');
  const res = (xs: typeof days) => sum(xs, (d) => d.usd_hedge_inr ?? 0);
  return (
    <div className="stack-lg">
      {head ? <PageHeader title="Dollar hedging" back="/ops" sub={`Aircraft rent, maintenance and dollar loans are paid in dollars; your fares are in ${money.plural}. Buy part of each week's dollars ${p.hedge_lead_weeks} weeks ahead, at the rate expected then plus ${pct(u.premium)}.`} /> : <p className="small muted">{`Aircraft rent, maintenance and dollar loans are paid in dollars; your fares are in ${money.plural}. Buy part of each week's dollars ${p.hedge_lead_weeks} weeks ahead, at the rate expected then plus ${pct(u.premium)}.`}</p>}
      <div className="split">
        <div className="stack-lg">
          <div className="card stack" style={{ gap: 8 }}>
            <div className="row" style={{ justifyContent: 'space-between', alignItems: 'baseline' }}>
              <div><div className="tiny muted">{Cap(money.word)} this week</div><div className="kpi-s" style={{ fontSize: 22 }}>{perDollar(fx)} a dollar</div></div>
              <Badge tone={weak >= 0.05 ? 'warn' : weak <= -0.05 ? 'good' : 'neutral'}>{Math.abs(weak) < 0.01 ? `about ${perDollar(Number(u.ref), money.indian ? 0 : 2)}` : `${pct(Math.abs(weak))} ${weak > 0 ? 'weaker' : 'stronger'} than ${perDollar(Number(u.ref), money.indian ? 0 : 2)}`}</Badge>
            </div>
            <div className="kv small">
              <span>Your dollar costs</span><span>{u.week_usd > 0 ? `${usd(u.week_usd)} a week (${inr(usdWeek)})` : 'none yet'}</span>
              {u.lock != null && <><span>A hedge bought now locks</span><span>{perDollar(u.lock)} a dollar (expected {perDollar(u.expected ?? 0)}, plus {pct(u.premium)})</span></>}
              <span>Already bought</span><span>{booked.length ? `weeks ${booked[0].week} to ${booked[booked.length - 1].week}` : 'nothing yet'}</span>
              {booked.length > 0 && <><span>at an average of</span><span>{perDollar(booked.reduce((s0, h) => s0 + h.rate, 0) / booked.length)} a dollar</span></>}
              <span>Hedge result last week</span><span className={res(week) >= 0 ? 'good' : 'bad-ink'}>{signed(res(week))}</span>
              <span>This quarter</span><span className={res(quarter) >= 0 ? 'good' : 'bad-ink'}>{signed(res(quarter))}</span>
            </div>
          </div>
          <h2>How much to hedge</h2>
          <Choices label="How much of the dollars to hedge" now={String(u.share)} pick={String(share)} onPick={(k) => setPick(Number(k))}
            items={options.map((h) => ({ key: String(h), name: h === 0 ? 'None' : pct(h), blurb: blurb(h), good_for: '' }))} />
        </div>
        <div className="stack-lg">
          <div className="card stack" style={{ gap: 10 }}>
            <div className="small muted">Dollar costs for weeks {wNow + p.hedge_lead_weeks} to {wNow + p.hedge_lead_weeks + 12} (the weeks this choice buys), in {money.plural}, with <strong style={{ color: 'var(--ink)' }}>{share === 0 ? 'no hedge' : `${pct(share)} hedged`}</strong>, if {money.word} then…</div>
            {usdWeek === 0 ? <p className="small muted">No dollar costs yet: they start with your first aircraft.</p> : rows.map(([s, label, c], i) => (
              <div key={s} className="hedge-row">
                <span className="small">{label}</span>
                <div className="hedge-bar"><i style={{ width: `${(100 * bills[i]) / top}%`, background: c }} /></div>
                <span className="small strong num">{inr(bills[i])}</span>
              </div>
            ))}
            {usdWeek > 0 && <div className="tiny muted">Best to worst case: <strong>{inr(bills[3] - bills[0])}</strong>. More hedging narrows it, for the {pct(u.premium)} premium.</div>}
          </div>
          <Button block disabled={share === u.share} busy={busy === 'usd'} onClick={() => run('usd', () => call('set_usd_hedge', { p_airline: airline.id, p_share: share }),
            share === 0 ? 'No new dollar hedges from next week. Hedges already bought run off.' : `Hedging ${pct(share)} from next week's purchase: dollars for week ${wNow + p.hedge_lead_weeks} on.`).then(() => setPick(null))}>Hedge this way</Button>
          <p className="tiny muted" style={{ textAlign: 'center' }}>Hedges already bought run off over {p.hedge_lead_weeks} weeks, so a change shows fully after {p.hedge_lead_weeks} weeks.
            International routes that sell abroad take some fares in dollars, a natural hedge: see each route's How it sells.</p>
        </div>
      </div>
    </div>
  );
}

/** Hedging (refactor, merge C): fuel and dollar hedging on one page, one tab each. /ops/fuel and /ops/dollars lead here. */
export function OpsHedging() {
  const [params, setParams] = useSearchParams();
  const show = params.get('show') === 'usd' ? 'usd' : 'fuel';
  return (
    <div className="stack-lg">
      <PageHeader title="Hedging" back="/ops" sub="Buy part of your fuel and your dollars weeks ahead, at the price expected then, so a shock costs you less." />
      <Seg block value={show} onChange={(v) => setParams({ show: v }, { replace: true })}
        options={[{ value: 'fuel', label: 'Fuel' }, { value: 'usd', label: 'Dollars' }]} />
      {show === 'fuel' ? <OpsFuel head={false} /> : <OpsDollar head={false} />}
    </div>
  );
}
