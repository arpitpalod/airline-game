// Home: what changed last week and the decisions waiting, each with a one-tap fix or a link to the screen that fixes it.
import { useState, type ReactNode } from 'react';
import { useNavigate } from 'react-router-dom';
import { call } from '../lib/api';
import { useAirlineDaily, useAirlineRow, useAirlineWeeks, useBases, useEvents, useFinance, useFleet, useGame, useMarketsFrom, usePilots, useRivals, useRouteDaily, useRoutes } from '../lib/data';
import { brandHeading, byWeek, demandWeek, routeStat, seatsDwarf, sumDaily } from '../lib/derive';
import { pairKey } from '../lib/game';
import { arrivalWeek, big, currentWeek, inr, num, pct, plural, weekLabel, weekOf, weeks, money } from '../lib/format';
import { useOpsDecisions } from './Ops';
import { ProfitBars } from '../components/charts';
import { useAction } from '../components/toast';
import { Feed } from '../components/Feed';
import { Badge, Button, Icon, Kpi, Loading, Logo } from '../components/ui';
import { MoreMenu } from '../components/home/MoreMenu';
import { GettingStarted } from '../components/home/GettingStarted';
import { GetReady, ReadyCard } from '../components/home/Ready';
import { ComingUp } from '../components/home/ComingUp';
import { QuickWins } from '../components/home/QuickWins';
import { AutopilotList } from '../components/Autopilot';

interface Alert { key: string; tone: 'warn' | 'info' | 'bad'; title: string; body: ReactNode; to?: string; action?: { label: string; run: () => void; busy?: boolean } }

export function Home() {
  const { airline, world, ref } = useGame();
  const row = useAirlineRow().data ?? airline;
  const fin = useFinance();
  const fleet = useFleet();
  const net = useRoutes();
  const bases = useBases();
  const daily = useAirlineDaily(84);
  const aw = useAirlineWeeks();
  const advance = [...(aw.data ?? [])].sort((a, b) => b.week - a.week)[0]?.advance_inr ?? null;
  const rd = useRouteDaily();
  const pilots = usePilots();
  const routes = net.data?.routes ?? [];
  const rots = net.data?.rotations ?? [];
  const endpoints = routes.flatMap((r) => [r.origin, r.dest]);
  const rivals = useRivals(endpoints);
  const mkts = useMarketsFrom(bases.data?.map((b) => b.iata) ?? []);
  const { run, busy } = useAction();
  const nav = useNavigate();
  const [menu, setMenu] = useState(false);
  const opsDecisions = useOpsDecisions();
  const events = useEvents();

  const days = daily.data ?? [];
  const wk = byWeek(days);
  const week = sumDaily(days.filter((d) => d.game_day > world.game_day - 7));   // last week (time moves a week at a time)
  const from7 = world.game_day - 6;
  // the direction while it is still red: last week against the average week of the four before
  const before = sumDaily(days.filter((d) => d.game_day <= world.game_day - 7 && d.game_day > world.game_day - 35));
  const trend = week.days >= 7 && before.days >= 14 ? week.netProfit - before.netProfit / (before.days / 7) : null;
  const flyingIn = row.first_flight_day - (world.game_day + 1);                    // days until first flights; <= 0 when flying

  // ---------- Alerts ----------
  const alerts: Alert[] = [];
  const f = fin.data;
  if (f && f.insolvent_days > 0) {
    alerts.push({ key: 'insolvent', tone: 'bad', title: `Out of cash for ${f.insolvent_days} days`, to: '/money',
      body: `Cash is below zero and the credit line is used up. After ${weeks(ref.param.insolvency_days)} the airline goes into administration. Cut costs, return aircraft or sell differently.` });
  }
  if (world.pilots && pilots.data) {
    for (const fm of pilots.data.families) {
      const c = pilots.data.crews[fm.id];
      if (!c || c.need === 0) continue;
      const sc = c.need - c.captains, sf = c.need - c.fos;
      if (sc > 0 || sf > 0) {
        alerts.push({ key: `p${fm.id}`, tone: 'warn', to: '/fleet', title: `Short of ${fm.name} pilots`,
          body: `${[sc > 0 ? `${sc} captain${sc === 1 ? '' : 's'}` : '', sf > 0 ? `${sf} first officer${sf === 1 ? '' : 's'}` : ''].filter(Boolean).join(' and ')} short. Flights with nobody to fly them are cancelled until more join. Pilots are hired for you at market pay and join in 4 weeks.` });
      }
    }
  }
  const fl = fleet.data ?? [];
  const flying = new Set(rots.map((r) => r.aircraft_id));
  // An idle aircraft at the same base as a grounded one of its type covers that one's flights (spec 14.3).
  const covering = new Set<string>();
  for (const g of fl.filter((a) => a.status === 'grounded' && flying.has(a.id))) {
    const spare = fl.find((s) => s.id !== g.id && !covering.has(s.id) && s.type_id === g.type_id && s.base_iata === g.base_iata && s.status === 'active' && !flying.has(s.id));
    if (spare) covering.add(spare.id);
  }
  for (const ac of fl) {
    if (ac.status === 'grounded') {
      const spare = fl.find((s) => s.id !== ac.id && s.type_id === ac.type_id && s.base_iata === ac.base_iata && s.status === 'active' && !flying.has(s.id));
      alerts.push({ key: `g${ac.id}`, tone: spare ? 'info' : 'warn', to: `/aircraft/${ac.id}`,
        title: `${ac.reg} is grounded until week ${arrivalWeek(ac.available_day)}`,
        body: spare ? `${spare.reg} is idle at ${ac.base_iata} and covers its flights.` : 'Its flights are cancelled until then, which hurts punctuality and brand. An idle aircraft of the same type at the same base would cover them.' });
    } else if (ac.status === 'active' && !flying.has(ac.id) && !covering.has(ac.id)) {
      alerts.push(flyingIn > 0
        ? { key: `i${ac.id}`, tone: 'info', to: `/aircraft/${ac.id}`, title: `${ac.reg} has no route yet`,
            body: `Give it one before your first flights in week ${weekOf(row.first_flight_day)}. From then it costs ${ac.terms?.holding === 'wet' ? 'the wet-lease minimum' : 'rent'} every week, flying or not.` }
        : { key: `i${ac.id}`, tone: 'warn', to: `/aircraft/${ac.id}`, title: `${ac.reg} is not flying`,
            body: `It still costs ${ac.terms?.holding === 'wet' ? 'the wet-lease minimum' : 'rent'} every week. Give it a route.` });
    } else if (ac.status === 'delivering' && ac.available_day - world.game_day <= 14 && !flying.has(ac.id)) {
      alerts.push({ key: `d${ac.id}`, tone: 'info', to: `/aircraft/${ac.id}`, title: `${ac.reg} arrives in week ${arrivalWeek(ac.available_day)}`,
        body: 'Plan its routes now so it flies from the week it arrives.' });
    }
  }
  for (const r of routes) {
    const s = routeStat(rd.data ?? [], r.id, from7);
    const name = `${ref.airport[r.origin]?.city ?? r.origin}–${ref.airport[r.dest]?.city ?? r.dest}`;
    if (s.lf != null && s.lf >= 0.95 && s.days >= 2) {
      const fare = Math.round((r.fare_econ * 1.05) / 50) * 50;
      alerts.push({ key: `f${r.id}`, tone: 'warn', to: `/route/${r.id}`, title: `${name} is full`,
        body: `${pct(s.lf)} of seats sold last week and ${num(s.spill)} travellers turned away. ${world.selling ? 'Top fares would earn more from the same seats.' : 'A higher fare would earn more from the same seats.'}`,
        action: world.selling ? undefined : { label: `Raise fare 5% to ${inr(fare)}`, busy: busy === `f${r.id}`,
          run: () => run(`f${r.id}`, () => call('set_fares', { p_airline: airline.id, p_route: r.id, p_fare_econ: fare, p_fare_biz: r.fare_biz }), `Fare on ${name} is now ${inr(fare)} from this week`) } });
    } else if (s.lf != null && s.lf < 0.6 && s.days >= 3) {
      const want = demandWeek(mkts.data?.[pairKey(r.origin, r.dest)], world.demand_scale);
      alerts.push({ key: `e${r.id}`, tone: 'warn', to: `/route/${r.id}`, title: `${name} is ${pct(s.lf)} full`,
        body: seatsDwarf(s.seats / 2 * (7 / Math.max(1, s.days)), want)
          ? `Only about ${num(want)} travellers a week each way want this route, with every airline, and you offer ${num(s.seats / 2 * (7 / Math.max(1, s.days)))} seats. No fare fills that: fly fewer flights, use a smaller aircraft, or move it to a busier route.`
          : `Empty seats cost almost as much as full ones. Try ${world.selling ? 'Fill every seat' : 'a lower fare'}, fewer flights, or a smaller aircraft.` });
    }
    const theirs = (rivals.data?.[pairKey(r.origin, r.dest)] ?? []).filter((x) => x.route.airline_id !== airline.id && x.weekly > 0);
    const cheapest = theirs.sort((a, b) => a.route.fare_econ - b.route.fare_econ)[0];
    if (cheapest && cheapest.route.fare_econ < r.fare_econ * 0.9 && (s.lf ?? 1) < 0.8) {
      alerts.push({ key: `u${r.id}`, tone: 'info', to: `/route/${r.id}`, title: `${cheapest.airline?.name ?? 'A rival'} is cheaper on ${name}`,
        body: `${inr(cheapest.route.fare_econ)} against your ${inr(r.fare_econ)}. ${world.selling ? 'Follow the market matches rivals' : 'Match it'}, or hold if your flights are full enough.` });
    }
  }
  const wet = fl.filter((a) => a.terms?.holding === 'wet' && a.status === 'active');
  if (wet.length && world.game_day + 1 - row.first_flight_day > 28) {
    alerts.push({ key: 'wet', tone: 'info', to: '/market', title: `${wet.length === 1 ? wet[0].reg + ' is' : wet.length + ' aircraft are'} still on wet lease`,
      body: 'A wet lease costs about twice as much as an operating lease. Lease an aircraft from the pool and return the wet one when it arrives.' });
  }

  // shocks in force on your network (0028): closed airports, fare caps, the airspace west of India; late aircraft
  const now = world.game_day + 1;
  const cityOf = (i: string) => ref.airport[i]?.city ?? i;
  for (const e of (events.data ?? []).filter((x) => x.starts_day <= now && (x.ends_day ?? now) >= now)) {
    const ap = e.payload?.airport as string | undefined;
    const hit = routes.filter((r) => (ap && [r.origin, r.dest].includes(ap)));
    if (e.kind === 'airport_closed' && ap && hit.length) {
      alerts.push({ key: `ac${e.id}`, tone: 'bad', to: `/route/${hit[0].id}`, title: `${cityOf(ap)} airport is closed until week ${weekOf(e.ends_day ?? now)}`,
        body: `Your ${plural(hit.length, 'route')} there ${hit.length === 1 ? 'is' : 'are'} cancelled and travellers refunded. Aircraft costs run on; nothing to do but wait.` });
    }
    const dom = hit.filter((r) => ref.airport[r.origin]?.country === ref.airport[r.dest]?.country);
    if (e.kind === 'fare_cap' && ap && dom.length) {
      alerts.push({ key: `fc${e.id}`, tone: 'info', to: `/route/${dom[0].id}`, title: `Economy fares to and from ${cityOf(ap)} are capped until week ${weekOf(e.ends_day ?? now)}`,
        body: `At ${num(Number(e.payload?.mult ?? 1.5), 1)} times the reference fare on ${plural(dom.length, 'route')}. Top fares sells at the cap, so seats go faster and earn less: Balanced or Fill every seat may earn more there for now.` });
    }
    if (e.kind === 'airspace_closed') {
      const lat = Number(e.payload?.lat_min ?? ref.param.airspace_lat_min ?? 23);
      const longer = routes.filter((r) => {
        const ends = [ref.airport[r.origin], ref.airport[r.dest]];
        const ind = ends.find((x) => x?.is_india), far = ends.find((x) => x && !x.is_india);
        return ind && far && ind.lat >= lat && ['GULF', 'EUR', 'NAM', 'CIS', 'AFR'].includes(far.region);
      });
      if (longer.length) alerts.push({ key: `as${e.id}`, tone: 'warn', to: `/route/${longer[0].id}`, title: `The airspace west of India is closed until week ${weekOf(e.ends_day ?? now)}`,
        body: `${plural(longer.length, 'route')} of yours fly round it: longer, with more fuel and crew hours, and aircraft that can no longer reach are cancelled. Check their results, or fly them from Mumbai or the south.` });
    }
  }
  for (const ac of fl.filter((a) => a.status === 'delivering' && (a.terms?.delay_weeks ?? 0) > 0)) {
    alerts.push({ key: `late${ac.id}`, tone: 'warn', to: `/aircraft/${ac.id}`, title: `${ac.reg} arrives ${plural(ac.terms!.delay_weeks!, 'week')} late, in week ${arrivalWeek(ac.available_day)}`,
      body: 'The maker is behind on deliveries. Flights planned on it before then are not sold. Keep a wet lease or another aircraft on them until it comes.' });
  }

  if (opsDecisions.length) {
    alerts.push({ key: 'ops', tone: 'info', to: '/ops', title: opsDecisions.length === 1 ? opsDecisions[0].title : `${opsDecisions.length} decisions in Ops`,
      body: opsDecisions.length === 1 ? `A decision on how you run the airline. Open Ops to see what it changes in ${money.plural}.` : opsDecisions.map((d) => d.title).join(' · ') });
  }

  const started = routes.length > 0 && rots.length > 0 && days.some((d) => d.pax > 0);
  const loading = fleet.isLoading || net.isLoading || fin.isLoading;

  return (
    <div className="stack-lg">
      <div className="page-head" style={{ marginBottom: 0 }}>
        <Logo code={row.code} color={row.livery?.color} lg />
        <div className="grow">
          <h1>{row.name}</h1>
          <div className="sub">{weekLabel(currentWeek(world), world.start_date)}{row.status !== 'active' ? ' · in administration' : ''}</div>
        </div>
        <button className="back phone-only" aria-label="Menu" onClick={() => setMenu(true)}><Icon name="more" /></button>
      </div>

      <div className="grid4-d">
        <Kpi label="Cash" value={f ? inr(f.cash_inr) : '…'} note={[f && f.debt_inr > 0 ? `${inr(f.debt_inr)} borrowed` : 'No borrowing',
          world.selling && advance != null ? `advance sales ${inr(advance)}` : null].filter(Boolean).join(' · ')} />
        <Kpi label="Last week's profit" value={week.days ? inr(week.netProfit, { sign: true }) : '–'} tone={week.days ? (week.netProfit >= 0 ? 'good' : 'bad') : undefined}
          note={week.days ? (trend != null && Math.abs(trend) >= 5e5
            ? `${trend > 0 ? 'Up' : 'Down'} ${inr(Math.abs(trend))} on the 4 weeks before` : `${num(week.pax)} passengers`) : flyingIn > 0 ? `First flights in ${weeks(Math.ceil(flyingIn / 7) * 7)}` : 'No flights yet'} />
        <Kpi label="Load factor, last week" value={week.ask > 0 ? pct(week.rpk / week.ask) : '–'}
          note={week.ask > 0 ? `RPK ÷ ASK · ${big(week.ask)} ASK flown · healthy 80 to 88%` : 'Seats sold ÷ seats flown · healthy 80 to 88%'} />
        <Kpi label="On time · Brand" value={`${pct(row.otp)} · ${num(row.brand)}`} note={(() => {
          const h = brandHeading(row.brand, row.brand_target, ref.param);   // 0047: falls fast, rebuilds slowly
          return !h ? 'Brand drives demand' : h.weeks === 0 ? `Brand steady at ${num(h.target)}`
            : `Brand heading to ${num(h.target)}, about ${weeks(h.weeks * 7)}`;
        })()} tone={row.brand_target != null && row.brand_target < row.brand - 1 ? 'bad' : undefined} />
      </div>

      <div className="split">
        <div className="stack-lg">

          {world.turn_mode === 'ready' && world.status === 'running' && world.game_day >= world.prelaunch_weeks * 7 && <ReadyCard />}
          {flyingIn > 0 && <GetReady ffd={row.first_flight_day} weeksLeft={Math.ceil(flyingIn / 7)} />}
          {!started && flyingIn <= 0 && <GettingStarted hasRoute={routes.length > 0} hasRotation={rots.length > 0} />}
          {world.selling && world.rm === 'v2' && <QuickWins />}

          <section className="stack">
            <h2>Needs your attention {alerts.length > 0 && <Badge tone="warn">{alerts.length}</Badge>}</h2>
            {loading ? <Loading h={90} /> : alerts.length === 0 ? (
              <div className="card small muted row"><Icon name="check" size={18} /> Nothing urgent. Check how your routes are selling.</div>
            ) : alerts.map((a) => (
              <div key={a.key} className={`card ${a.tone}`}>
                <div className="row" style={{ alignItems: 'flex-start' }}>
                  <div className="grow">
                    <h3>{a.title}</h3>
                    <p className="small" style={{ marginTop: 4 }}>{a.body}</p>
                  </div>
                </div>
                <div className="row wrap" style={{ marginTop: 10 }}>
                  {a.action && <Button size="sm" busy={a.action.busy} onClick={a.action.run}>{a.action.label}</Button>}
                  {a.to && <Button size="sm" kind="secondary" onClick={() => nav(a.to!)}>Open</Button>}
                </div>
              </div>
            ))}
          </section>
          {world.selling && world.rm === 'v2' && <AutopilotList quiet />}
        </div>

        <div className="stack-lg">
          <ComingUp />
          <div className="card">
            <div className="card-title"><h2>Profit by week</h2><span className="small muted">after interest and tax, last 12 weeks</span></div>
            {daily.isLoading ? <Loading /> : <ProfitBars points={wk.map((w) => ({ day: w.week, v: w.netProfit }))} />}
            {week.days > 0 && <p className="small muted" style={{ marginTop: 8 }}>Last week: {inr(week.revenue)} revenue, {inr(week.netProfit, { sign: true })} profit.</p>}
          </div>
          <Feed limit={8} more />
        </div>
      </div>
      {menu && <MoreMenu onClose={() => setMenu(false)} />}
    </div>
  );
}
