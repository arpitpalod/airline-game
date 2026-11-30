// Studies (refactor, merge A): every route study and hub study the airline paid for, newest first, and what each kind
// costs. A route study is commissioned from a market's page, a hub study from an airport's sheet on the Network screen.
import { Link } from 'react-router-dom';
import { useGame, useHubStudies, useRoutes, useStudies } from '../lib/data';
import { inr, num, weekOf } from '../lib/format';
import { Badge, Loading, PageHeader } from '../components/ui';

export function Studies() {
  const { ref, world } = useGame();
  const rs = useStudies(), hs = useHubStudies(), net = useRoutes();
  if (!rs.data || !hs.data) return <div className="stack-lg"><PageHeader title="Studies" back="/" /><Loading /></div>;
  const name = (x: string) => ref.airport[x]?.city ?? x;
  const now = world.game_day + 1;
  const flown = (a: string, b: string) => (net.data?.routes ?? []).find((r) => (r.origin === a && r.dest === b) || (r.origin === b && r.dest === a));
  const items = [
    ...rs.data.map((s) => ({ key: `r${s.id}`, day: s.game_day, kind: s.depth === 'full' ? 'Full route study' : 'Quick route study',
      what: `${name(s.a)} – ${name(s.b)}`, to: flown(s.a, s.b) ? `/route/${flown(s.a, s.b)!.id}` : `/network?airport=${s.b}`, note: s.gem_note ?? null, extra: '' })),
    ...hs.data.map((s) => ({ key: `h${s.id}`, day: s.game_day, kind: 'Hub and route study', what: name(s.hub),
      to: `/network?airport=${s.hub}`, note: (s.result.gems ?? []).length ? `${s.result.gems!.length} unusual ${s.result.gems!.length === 1 ? 'event' : 'events'} ahead` : null,
      extra: `${num(s.result.now.conn_wk)} connecting a week now, ${num(s.result.suggested.conn_wk)} with the suggested ${s.result.suggested.spokes.length} routes` })),
  ].sort((x, y) => y.day - x.day);
  return (
    <div className="stack-lg">
      <PageHeader title="Studies" back="/" sub="What you paid to learn: route studies from a market's page, hub studies from an airport on the Network screen." />
      <div className="card">
        <h2>Prices</h2>
        <div className="kv small">
          <span>Quick route study: the market, its carriers and what is coming</span><span>{inr(ref.param.study_quick_inr)}</span>
          <span>Full route study: also its loads, the travellers turned away and untapped, and next quarter</span><span>{inr(ref.param.study_full_inr)}</span>
          <span>Hub and route study: every route out of an airport, connections and a suggested network</span><span>{inr(ref.param.hub_study_inr)}</span>
        </div>
      </div>
      <div className="card flush">
        <div className="list">
          {items.length === 0 && <div className="item small muted">No studies yet.</div>}
          {items.map((x) => (
            <Link key={x.key} to={x.to} className="item link" style={{ alignItems: 'flex-start', color: 'inherit' }}>
              <span className="faint num small" style={{ width: 58, flexShrink: 0 }}>Wk {weekOf(Math.max(x.day, 1))}</span>
              <div className="grow">
                <div className="strong small">{x.what} <span className="tiny muted">· {x.kind}{now - x.day > 91 ? ' · old' : ''}</span></div>
                {x.extra && <div className="tiny muted">{x.extra}</div>}
                {x.note && <div className="small"><Badge tone="accent">Unusual demand</Badge> {x.note}</div>}
              </div>
            </Link>
          ))}
        </div>
      </div>
    </div>
  );
}
