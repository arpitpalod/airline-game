// Studies the airline pays for: a route study (0012) of one market, and a hub and route study (0040) of every route out of
// one airport with its own and connecting travellers. Both cards share one shell (refactor, part 4).
import { useState, type ReactNode } from 'react';
import { call } from '../lib/api';
import { useFinance, useGame, useHubStudies, useMarketsFrom, useStudies, type HubStudy, type RouteStudy } from '../lib/data';
import { inr, num, pct } from '../lib/format';
import { pairKey } from '../lib/game';
import { useAction } from './toast';
import { Badge, Button } from './ui';
import { ShortNote } from './Cash';

const range = (lo: number | null, hi: number | null, f: (x: number) => string = (x) => num(x)) =>
  lo == null || hi == null ? '–' : lo === hi ? f(lo) : `${f(lo)} to ${f(hi)}`;

const wk = (x: number | null) => (x == null ? null : x * 7);   // studies estimate a day; shown by the week

function Findings({ s }: { s: RouteStudy }) {
  // 0059: a study is what autopilot now knows of the market; shown once autopilot prices from what it has learned
  const m = useMarketsFrom([s.a]).data?.[pairKey(s.a, s.b)];
  const fed = m && (m.est_src === 'quick' || m.est_src === 'full') && m.est_hi != null && m.est_lo != null && m.est_hi > m.est_lo * 1.05;
  return (
    <div className="stack">
      {s.flying_lo == null && <p className="small">Nobody flies it now. With one airline flying it twice a day at the reference fare,
        about <strong>{range(wk(s.untapped_lo), wk(s.untapped_hi))}</strong> travellers a week would fly each way.</p>}
      {s.gem_note && <p className="small"><Badge tone="accent">Unusual demand</Badge> {s.gem_note}</p>}
      <div className="kv">
        {s.flying_lo != null && <>
          <span>Airlines flying it</span><span>{s.carriers}</span>
          <span>Flying it a week, each way</span><span>{range(wk(s.flying_lo), wk(s.flying_hi))}</span>
          <span>Turned away a week, each way</span><span>{range(wk(s.turned_lo), wk(s.turned_hi))}</span>
          <span>Seats filled, all airlines</span><span>{range(s.lf_lo, s.lf_hi, (x) => pct(x))}</span>
        </>}
        {s.biz_share != null && <>
          <span>Business · leisure · budget</span><span>{pct(s.biz_share)} · {pct(s.lei_share)} · {pct(s.bud_share)}</span>
          <span>Demand next quarter</span><span>{s.next_qtr! >= 1 ? '+' : '−'}{pct(Math.abs(s.next_qtr! - 1))} vs today</span>
        </>}
      </div>
      {fed && <div className="tiny muted" data-study-autopilot>Autopilot now plans from this study</div>}
    </div>
  );
}

export function StudyCard({ a, b, flat }: { a: string; b: string; flat?: boolean }) {
  const { ref, world, airline } = useGame();
  const studies = useStudies();
  const { run, busy } = useAction();
  const key = pairKey(a, b);
  const last = (studies.data ?? []).find((s) => pairKey(s.a, s.b) === key);
  const age = last ? world.game_day + 1 - last.game_day : null;
  const fresh = !!last && age! <= ref.param.study_valid_days;
  const commission = (depth: 'quick' | 'full') => run(depth, () => call('route_study', { p_airline: airline.id, p_a: a, p_b: b, p_depth: depth }),
    'Study done. The findings are below.');
  return (
    <StudyShell title="Route study" flat={flat} age={age} fresh={fresh} badge={last ? (last.depth === 'full' ? 'Full' : 'Quick') : undefined} busy={busy}
      findings={last && fresh ? <Findings s={last} /> : null}
      intro={<p className="small muted">{last ? 'Your last study of this route is out of date. ' : ''}A study estimates what the market is doing: how many travellers fly it with every airline, how many are turned away and how full the flights are. Estimates come as a range and can be off.</p>}
      buttons={[{ key: 'quick', label: 'Quick study', cost: ref.param.study_quick_inr, run: () => commission('quick') },
        { key: 'full', label: 'Full study', cost: ref.param.study_full_inr, run: () => commission('full') }]}
      note={<p className="tiny muted">Quick: within about ±{Math.round(ref.param.study_quick_width * 100)}%. Full: within about ±{Math.round(ref.param.study_full_width * 100)}%, plus the traveller mix and next quarter's demand.</p>} />
  );
}

/** One study card (refactor, part 4): a title with the last study's age, its findings or what a study would show, the
 *  buttons that commission one at its price, and a note when cash is short. */
function StudyShell({ title, flat, age, fresh, badge, findings, intro, buttons, busy, note }: {
  title: string; flat?: boolean; age: number | null; fresh: boolean; badge?: string; findings: ReactNode; intro: ReactNode;
  buttons: { key: string; label: string; cost: number; run: () => void }[]; busy: string | null; note?: ReactNode;
}) {
  const fin = useFinance();
  const cash = fin.data ? Number(fin.data.cash_inr) : null;
  const short = (cost: number) => (cash == null || !(cost > 0) ? 0 : Math.max(0, Math.ceil(cost - cash)));
  const costs = buttons.map((b) => b.cost);
  const noteCost = costs.filter((c) => short(c) > 0).sort((x, y) => x - y)[0] ?? Math.max(...costs);   // the cheapest you cannot pay
  return (
    <div className={flat ? 'stack' : 'card stack'}>
      <div className="card-title" style={{ marginBottom: 0 }}>
        <h2>{title}</h2>
        {age != null && <Badge tone={fresh ? 'info' : 'warn'}>{badge ? `${badge} · ` : ''}{age < 7 ? 'this week' : `${Math.floor(age / 7)} ${age < 14 ? 'week' : 'weeks'} old`}</Badge>}
      </div>
      {findings ?? intro}
      <div className="row wrap">
        {buttons.map((b) => (
          <Button key={b.key} size="sm" kind="secondary" busy={busy === b.key} disabled={short(b.cost) > 0} onClick={b.run}>{b.label} · {inr(b.cost)}</Button>
        ))}
      </div>
      <ShortNote cost={noteCost} />
      {note}
    </div>
  );
}

function HubFindings({ s }: { s: HubStudy }) {
  const { ref } = useGame();
  const r = s.result;
  const [all, setAll] = useState(false);
  const name = (x: string) => ref.airport[x]?.city ?? x;
  const spokes = all ? r.spokes : r.spokes.slice(0, 12);
  return (
    <div className="stack">
      <div className="kv small">
        <span>Connecting a week, your routes here now</span><span>{num(r.now.conn_wk)} ({r.now.spokes} {r.now.spokes === 1 ? 'route' : 'routes'})</span>
        <span>With the suggested {r.suggested.spokes.length} routes</span><span>{num(r.suggested.conn_wk)}</span>
        <span>Other airlines flying from here</span><span>{r.rivals.flying}, of which {r.rivals.connecting} sell connections</span>
      </div>
      <table className="table">
        <thead><tr><th>Route</th><th className="r">Own a week</th><th className="r">Connecting</th><th className="r">Airlines</th></tr></thead>
        <tbody>
          {spokes.map((x) => (
            <tr key={x.x} className={x.yours ? 'me' : ''}>
              <td>{name(x.x)} {x.suggested && <Badge tone="accent">suggested</Badge>}{x.yours && !x.network && <Badge tone="warn">nonstop only</Badge>}</td>
              <td className="r num">{num(x.own_wk)}</td><td className="r num">{num(x.conn_wk)}</td><td className="r num">{x.carriers}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {r.spokes.length > 12 && <Button size="sm" kind="secondary" onClick={() => setAll(!all)}>{all ? 'Show the best 12' : `Show all ${r.spokes.length}`}</Button>}
      {(r.gems ?? []).length > 0 && (
        <div className="stack" style={{ gap: 4 }}>
          <h3>Unusual demand ahead</h3>
          {r.gems!.map((g, i) => (
            <p key={i} className="small" style={{ margin: 0 }}><Badge tone="accent">{g.kind}</Badge>{' '}
              {g.at.includes('-') ? g.at.split('-').map(name).join(' – ') : name(g.at)}, weeks {g.from_week}{g.to_week > g.from_week ? ` to ${g.to_week}` : ''}</p>
          ))}
        </div>
      )}
      <h3>Top connecting markets through {name(r.hub)}</h3>
      <table className="table">
        <thead><tr><th>Market</th><th className="r">A week</th><th className="r">Detour</th><th className="r">Nonstops</th></tr></thead>
        <tbody>
          {r.markets.map((m) => (
            <tr key={m.a + m.b}>
              <td>{name(m.a)} – {name(m.b)}</td><td className="r num">{num(m.conn_wk)}</td>
              <td className="r num">{m.detour > 1.005 ? `+${Math.round((m.detour - 1) * 100)}%` : '–'}</td>
              <td className="r num">{m.nonstops}{m.outside ? ' + airlines abroad' : ''}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <p className="tiny muted">Travellers a week each way. Own: with you alone flying the route twice a day at the reference fare. Connecting: daily connections at {Math.round(Number(ref.param.hub_study_conn_pct) * 100)}% of the two routes' reference fares, if every route here sold network-based, against today's nonstops. Each figure is within about ±{Math.round(r.width * 100)}% and carries its own error; rivals' moves change them.</p>
    </div>
  );
}

/** Hub and route study for one airport (0040). */
export function HubStudyCard({ iata, flat }: { iata: string; flat?: boolean }) {
  const { ref, world, airline } = useGame();
  const studies = useHubStudies();
  const { run, busy } = useAction();
  const last = (studies.data ?? []).find((s) => s.hub === iata);
  const age = last ? world.game_day + 1 - last.game_day : null;
  return (
    <StudyShell title="Hub and route study" flat={flat} age={age} fresh={age != null && age <= 91} busy={busy}
      findings={last ? <HubFindings s={last} /> : null}
      intro={<p className="small muted">Every route out of {ref.airport[iata]?.city ?? iata}: its own travellers and the connecting travellers it could carry through here, the best connecting markets, and the connections to expect with your routes now and with a suggested set.</p>}
      buttons={[{ key: 'hub', label: last ? 'Study again' : 'Study this hub', cost: Number(ref.param.hub_study_inr),
        run: () => run('hub', () => call('hub_study', { p_airline: airline.id, p_hub: iata }), 'Study done. The findings are below.') }]} />
  );
}
