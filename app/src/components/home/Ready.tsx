// Home's cards for the start of a world: When all are ready (0027) and the pre-launch countdown (0018).
import { useNavigate } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../../lib/api';
import { useFleet, useGame, usePilots, useRoutePlans, useRoutes, useStrategies } from '../../lib/data';
import { clock } from '../../lib/game';
import { arrivalWeek, currentWeek, dateLabel, plural, realTime, weekOf, weeks } from '../../lib/format';
import type { Route } from '../../lib/types';
import { useAction } from '../toast';
import { Button } from '../ui';

/** When all are ready (0027): the next week is played as soon as every player has tapped Ready, and at the latest when
 *  the clock runs out. */
export function ReadyCard() {
  const { airline, world } = useGame();
  const { run, busy } = useAction();
  const players = useQuery({
    queryKey: ['w', world.id, 'ready', world.game_day], refetchInterval: 20_000,
    queryFn: () => rows<{ id: string; ready_day: number | null }>(supabase.from('airlines').select('id,ready_day')
      .eq('world_id', world.id).eq('is_ai', false).eq('status', 'active')),
  });
  const all = players.data ?? [];
  const ready = all.filter((a) => (a.ready_day ?? -1) >= world.game_day);
  const me = ready.some((a) => a.id === airline.id);
  const c = clock(world);
  const set = (on: boolean) => run('ready', () => call('set_ready', { p_airline: airline.id, p_ready: on }), on ? 'Ready. The week is played once everyone is.' : 'Not ready: the week waits for you or the clock.');
  return (
    <div className={`card ${me ? 'good' : 'info'} stack`}>
      <div className="row">
        <div className="grow">
          <h3>Week {currentWeek(world)} · {ready.length} of {all.length} ready</h3>
          <p className="small" style={{ marginTop: 4 }}>
            {me ? 'You are ready. ' : 'Tap Ready when your decisions for the week are made. '}
            The week is played as soon as everyone is ready{c.nextInSec != null ? `, and at the latest in about ${realTime(c.nextInSec)}` : ''}.
          </p>
        </div>
      </div>
      <div>{me
        ? <Button size="sm" kind="secondary" busy={busy === 'ready'} onClick={() => set(false)}>Not ready yet</Button>
        : <Button size="sm" busy={busy === 'ready'} onClick={() => set(true)}>Ready</Button>}</div>
    </div>
  );
}

/** Before the first flights: what is ready and what still needs doing (the pre-launch checklist). */
export function GetReady({ ffd, weeksLeft }: { ffd: number; weeksLeft: number }) {
  const { world, ref } = useGame();
  const net = useRoutes();
  const fleet = useFleet();
  const plans = useRoutePlans();
  const strategies = useStrategies();
  const pilots = usePilots();
  const nav = useNavigate();
  const routes = net.data?.routes ?? [];
  const rots = net.data?.rotations ?? [];
  const fl = (fleet.data ?? []).filter((a) => ['active', 'delivering', 'grounded', 'refit'].includes(a.status));
  const city = (i: string) => ref.airport[i]?.city ?? i;
  const rname = (r: Route) => `${city(r.origin)}–${city(r.dest)}`;
  const listOf = (xs: string[]) => (xs.length <= 3 ? xs.join(', ') : `${xs.slice(0, 3).join(', ')} and ${xs.length - 3} more`);
  const fw = weekOf(ffd);
  const items: { done: boolean; title: string; body: string; to: string }[] = [];

  const withAc = new Set(rots.map((r) => r.route_id));
  const bare = routes.filter((r) => !withAc.has(r.id));
  if (!routes.length) items.push({ done: false, title: 'No routes yet', to: '/network', body: 'Open a route from your base. It goes on sale at once, for flights up to 26 weeks ahead.' });
  else items.push({ done: bare.length === 0, to: '/network', title: `${plural(routes.length, 'route')} on sale`,
    body: bare.length ? `${listOf(bare.map(rname))} ${bare.length === 1 ? 'has' : 'have'} no aircraft yet, so nothing sells there.`
      : `${listOf(routes.map(rname))}: tickets sell for flights up to 26 weeks ahead.` });
  if (routes.length && plans.data && strategies.data) {
    const n: Record<string, number> = {};
    for (const r of routes) { const k = plans.data[r.id] ?? 'balanced'; n[k] = (n[k] ?? 0) + 1; }
    const used = strategies.data.filter((s) => n[s.key]);
    const mix = used.length === 1 ? `All on ${used[0].name}` : used.map((s) => `${s.name} on ${plural(n[s.key], 'route')}`).join(', ');
    items.push({ done: true, to: '/network', title: 'How they sell', body: `${mix}. Change it on each route's page.` });
  }
  const flying = new Set(rots.map((r) => r.aircraft_id));
  const issues: string[] = [];
  for (const a of fl) {
    if (a.status === 'grounded' && a.available_day > ffd)
      issues.push(`${a.reg} is grounded until week ${arrivalWeek(a.available_day)}: its flights before then are cancelled unless an idle aircraft of its type at ${a.base_iata} covers them.`);
    else if (a.available_day > ffd) issues.push(`${a.reg} arrives in week ${arrivalWeek(a.available_day)}, after your first flights.`);
    if (!flying.has(a.id)) issues.push(`${a.reg} has no route yet.`);
  }
  if (fl.length) items.push({ done: issues.length === 0, to: '/fleet', title: plural(fl.length, 'aircraft', 'aircraft'),
    body: issues.length ? issues.join(' ') : `All ready for week ${fw}, each with a route.` });
  if (world.pilots && pilots.data) {
    let sc = 0, sf = 0;
    for (const fm of pilots.data.families) {
      const c = pilots.data.crews[fm.id];
      if (!c || c.need === 0) continue;
      sc += Math.max(0, c.need - c.captains); sf += Math.max(0, c.need - c.fos);
    }
    items.push({ done: sc + sf === 0, to: '/fleet', title: 'Pilots',
      body: sc + sf === 0 ? 'A crew for every aircraft.' : `${[sc ? plural(sc, 'captain') : '', sf ? plural(sf, 'first officer') : ''].filter(Boolean).join(' and ')} short. They are hired for you at market pay and join in 4 weeks.` });
  }
  return (
    <div className="card info stack">
      <div>
        <h2>Pre-launch: {weeks(weeksLeft * 7)} to your first flights</h2>
        <p className="small" style={{ marginTop: 4 }}>Your first flights are on {dateLabel(ffd, world.start_date, true)}, week {fw}. Until then nothing flies and nothing is
          charged, but tickets already sell. Aircraft take weeks to arrive.</p>
      </div>
      <div className="checklist" aria-label="Get ready">
        {items.map((it) => (
          <button key={it.title} type="button" className={`check ${it.done ? 'done' : 'todo'}`} onClick={() => nav(it.to)}>
            <span className="m" aria-hidden>{it.done ? '✓' : '!'}</span>
            <span className="grow"><span className="t">{it.title}</span><span className="d">{it.body}</span></span>
          </button>
        ))}
      </div>
    </div>
  );
}
