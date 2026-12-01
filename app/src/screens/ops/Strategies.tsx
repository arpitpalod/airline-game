// The fleet-wide strategy pages of Ops (0023): maintenance strategy and operating style.
import { Fragment, useState } from 'react';
import { Link } from 'react-router-dom';
import { call } from '../../lib/api';
import { useGame, useMaintPlans, useOpStyles, useOpsPreview } from '../../lib/data';
import { inr, money, num, pct, perKg, plural, weekOf } from '../../lib/format';
import { useAction } from '../../components/toast';
import { Button, Loading, PageHeader } from '../../components/ui';
import { CashButton } from '../../components/Cash';
import { Choices, Expect } from '../../components/Choices';
import { signed } from './Hedging';
import { costChart } from '../Ops';

export function OpsMaint() {
  const { airline } = useGame();
  const pv = useOpsPreview();
  const plans = useMaintPlans();
  const { run, busy } = useAction();
  const [pick, setPick] = useState<string | null>(null);
  const p = pv.data;
  if (!p || !plans.data) return <div className="stack-lg"><PageHeader title="Maintenance strategy" back="/ops" /><Loading /></div>;
  const key = (pick ?? p.plan_next ?? p.plan) as string;
  const sel = p.plans.find((x) => x.key === key)!;
  const now = p.plans.find((x) => x.key === p.plan)!;
  const meta = plans.data.find((x) => x.key === key)!;
  const locked = p.day < p.locked_until && key !== p.plan;
  const pending = p.plan_next === key;
  const commit = locked ? `Your ${(plans.data.find((x) => x.key === p.plan)?.name ?? "strategy").toLowerCase()} runs until week ${weekOf(p.locked_until)}: you can change from then.`
    : sel.lock_weeks > 0 ? `Runs ${sel.lock_weeks} weeks once it takes effect.` : sel.setup_inr > 0 ? `${inr(sel.setup_inr)} to set up, paid now; opens ${sel.setup_weeks} weeks later.` : 'Change any time; it takes effect from next week.';
  return (
    <div className="stack-lg">
      <PageHeader title="Maintenance strategy" back="/ops" sub={p.aircraft === 0
        ? 'One way for the whole fleet. You have no aircraft of your own yet: wet-leased aircraft come with their own maintenance, so your strategy starts with the first aircraft you lease or buy.'
        : `One way for the whole fleet: ${plural(p.aircraft, 'aircraft', 'aircraft')} of your own, average age ${p.avg_age} years.`} />
      {p.plan_next && <div className="card info small">{plans.data.find((x) => x.key === p.plan_next)?.name} takes effect in week {weekOf(p.plan_next_day ?? 1)}.</div>}
      {p.day < p.locked_until && <div className="card small muted">Your {plans.data.find((x) => x.key === p.plan)?.name.toLowerCase()} runs until week {weekOf(p.locked_until)}.</div>}
      <div className="split">
        <div className="stack-lg">
          <Choices label="Maintenance strategy" now={p.plan} pick={key} onPick={setPick} items={plans.data} />
        </div>
        <div className="stack-lg">
          <Expect title={<>Expect for your fleet with <strong style={{ color: 'var(--ink)' }}>{meta.name}</strong></>} note={commit}
            items={[
              { label: 'Maintenance a week', v: inr(sel.cost_week), note: key === p.plan ? 'now' : signed(sel.cost_week - now.cost_week) + ' against now', tone: sel.cost_week < now.cost_week ? 'good' : sel.cost_week > now.cost_week ? 'bad' : undefined },
              { label: 'Groundings a quarter', v: sel.groundings_qtr.toFixed(1), note: `about ${Math.round(sel.days_qtr)} aircraft-days on the ground` },
              { label: 'On-time effect', v: sel.otp_delta === 0 ? '±0' : `${sel.otp_delta > 0 ? '+' : '−'}${Math.round(Math.abs(sel.otp_delta) * 100)} points` },
              { label: 'Ageing', v: meta.age_k === 0 ? 'Flat' : `+${pct(meta.age_k)} a year`, note: 'how bills grow as aircraft age' },
            ]} />
          {costChart(p) && <div className="card stack" style={{ gap: 6 }}>
            <div className="small strong">Cost a week by fleet size</div>
            {costChart(p)}
            <div className="legend"><span><i style={{ background: '#1E5AA8' }} />Flight-hour contract</span><span><i style={{ background: '#9AA3B2' }} />Pay as you go</span><span><i style={{ background: 'var(--accent)' }} />Own hangar</span></div>
            <div className="tiny muted">Costs only, at today's flying and ages; groundings come on top. Spare aircraft at the same base cover a grounding.</div>
          </div>}
          <CashButton cost={key === p.plan || pending || locked ? 0 : sel.setup_inr} block disabled={(key === p.plan && !p.plan_next) || pending || locked} busy={busy === 'maint'}
            onClick={() => run('maint', () => call<{ from_day: number | null }>('set_maint_plan', { p_airline: airline.id, p_plan: key }),
              (r) => r.from_day == null ? `Staying with ${meta.name.toLowerCase()}.` : `${meta.name} from week ${weekOf(r.from_day)}.`).then(() => setPick(null))}>
            {key === p.plan ? (p.plan_next ? `Stay with ${meta.name.toLowerCase()}` : 'Your strategy now') : pending ? 'On its way' : locked ? `Locked until week ${weekOf(p.locked_until)}`
              : sel.setup_inr > 0 ? `Set up ${meta.name.toLowerCase()} · ${inr(sel.setup_inr)}` : `Switch to ${meta.name.toLowerCase()}`}
          </CashButton>
        </div>
      </div>
    </div>
  );
}

export function OpsStyle() {
  const { airline } = useGame();
  const pv = useOpsPreview();
  const styles = useOpStyles();
  const { run, busy } = useAction();
  const [pick, setPick] = useState<string | null>(null);
  const p = pv.data;
  if (!p || !styles.data) return <div className="stack-lg"><PageHeader title="Operating style" back="/ops" /><Loading /></div>;
  const key = (pick ?? p.style) as string;
  const sel = p.styles.find((x) => x.key === key)!;
  const std = p.styles.find((x) => x.key === 'standard')!;
  const meta = styles.data.find((x) => x.key === key)!;
  const caveat = sel.over > 0 ? `${plural(sel.over, 'aircraft', 'aircraft')} would no longer fit their schedules: they fly late until you trim their round trips (below).`
    : key === 'quick' ? 'The extra round trips earn nothing until you add them to routes.'
    : key === 'saver' ? 'Flights land later, so on-time slips; business travellers notice most.' : key === 'punctual' ? 'Better punctuality lifts the brand, which brings travellers back.' : 'Nothing changes.';
  return (
    <div className="stack-lg">
      <PageHeader title="Operating style" back="/ops" sub="How fast your aircraft fly and how quickly they turn round, for the whole fleet." />
      <div className="split">
        <div className="stack-lg">
          <Choices label="Operating style" now={p.style} pick={key} onPick={setPick} items={styles.data} />
        </div>
        <div className="stack-lg">
          <Expect title={<>Expect for your fleet with <strong style={{ color: 'var(--ink)' }}>{meta.name}</strong>, at today's fuel price</>} note={caveat}
            items={[
              { label: 'Fuel a week', v: inr(sel.fuel_week), note: key === 'standard' ? `at ${perKg(p.fuel_price)} a kg` : `${signed(sel.fuel_week - std.fuel_week)} against Standard`, tone: sel.fuel_week < std.fuel_week ? 'good' : sel.fuel_week > std.fuel_week ? 'bad' : undefined },
              { label: 'Round trips that fit', v: num(sel.trips_fit), note: `you fly ${num(sel.trips_week)} a week${sel.trips_fit !== std.trips_fit ? ` · ${sel.trips_fit > std.trips_fit ? '+' : '−'}${num(Math.abs(sel.trips_fit - std.trips_fit))} against Standard` : ''}` },
              { label: 'Other costs a week', v: sel.other_week ? signed(sel.other_week) : `±${money.symbol}0`, note: key === 'quick' ? 'crew allowance per quick turn' : key === 'saver' ? 'flying pay and maintenance by the hour' : 'nothing extra', tone: sel.other_week > 0 ? 'bad' : undefined },
              { label: 'On time, once settled', v: pct(sel.otp), note: `from your schedules${sel.brand_delta ? ` · brand ${sel.brand_delta > 0 ? 'rises' : 'dips'}` : ''}`,
                tone: sel.otp > std.otp + 0.004 ? 'good' : sel.otp < std.otp - 0.004 ? 'bad' : undefined },
              // 0047: what running late costs at this style's on-time, from your last 4 weeks of delays
              { label: 'Delays a week', v: inr(sel.delay_week ?? 0),
                note: !std.delay_week ? 'from your last 4 weeks: no delay costs yet' : key === 'standard' ? 'meals, refunds, compensation, overtime, missed connections'
                  : `${signed((sel.delay_week ?? 0) - std.delay_week)} against Standard`,
                tone: (sel.delay_week ?? 0) < (std.delay_week ?? 0) - 1 ? 'good' : (sel.delay_week ?? 0) > (std.delay_week ?? 0) + 1 ? 'bad' : undefined },
            ]} />
          {/* 0045 (finding 1): the aircraft this style pushes past their flying window, before you switch */}
          {(sel.over_list ?? []).length > 0 && (
            <div className="card warn stack" style={{ gap: 6 }}>
              <div className="small"><strong>Past their flying window with {meta.name}</strong>: trim their round trips, or they run late.</div>
              <div className="kv small">
                {sel.over_list.map((x) => <Fragment key={x.aircraft_id}><Link to={`/aircraft/${x.aircraft_id}`}>{x.reg}</Link>
                  <span>{num(x.hours, 1)} of {num(x.window)} hours · on time {pct(x.otp)}</span></Fragment>)}
              </div>
            </div>
          )}
          <Button block disabled={key === p.style} busy={busy === 'style'}
            onClick={() => run('style', () => call<{ over: number }>('set_op_style', { p_airline: airline.id, p_style: key }),
              (r) => `${meta.name} from the next day flown.${r.over ? ` ${plural(r.over, 'aircraft', 'aircraft')} no longer fit their schedules.` : ''}`).then(() => setPick(null))}>
            {key === p.style ? 'Your style now' : sel.over > 0 ? 'Fly this way anyway' : 'Fly this way'}</Button>
          <p className="tiny muted" style={{ textAlign: 'center' }}>Pilot and cabin crew salaries are not affected.</p>
        </div>
      </div>
    </div>
  );
}
