// Home's Coming up card.
import { useDemandEvents, useGame, useHubStudies, useNews, useRoutes, useStudies } from '../../lib/data';
import { effectText, touches, upcomingEvents } from '../../lib/events';
import { calDate, dateLabel, weekOf, money } from '../../lib/format';
import { Badge } from '../ui';

/** Coming up (refactor, merge B): one list of the demand events ahead as a player can know them: the region's festivals
 *  and events (public calendar), unusual demand found by the airline's own studies, and rumours in the news. The engine
 *  keeps them apart (festivals in demand_events, gems hidden in game.world_gems); only what the airline may see is shown. */
export function ComingUp() {
  const { world, ref } = useGame();
  const ev = useDemandEvents();
  const net = useRoutes();
  const hubs = useHubStudies(), studies = useStudies(), news = useNews(40);
  const day = world.game_day + 1, wk = weekOf(day);
  const routes = net.data?.routes ?? [];
  const name = (x: string) => ref.airport[x]?.city ?? x;
  type Row = { key: string; sort: number; date?: { start: number; end: number }; title: string; badge?: string; note?: string; sub?: string };
  const rows: Row[] = [];
  // 0037: only the world's region's calendar
  for (const { e, start, end } of upcomingEvents((ev.data ?? []).filter((x) => (x.region ?? 'india') === money.region), day, 13 * 7)) {
    const mine = routes.filter((r) => touches(e, r.origin, r.dest, ref.airport)).length;
    rows.push({ key: `f${e.id}-${start}`, sort: start, date: { start, end }, title: `${e.name}${start <= day ? ' · now' : ''}`, note: e.note,
      sub: `${dateLabel(start, world.start_date)} to ${dateLabel(end, world.start_date)} · week ${weekOf(start)}${end > start + 6 ? ` to ${weekOf(end)}` : ''} · ${effectText(e)}${mine ? ` · ${mine} of your routes` : ''}` });
  }
  // gems a hub study found (each figure as of the study; the study lists the next 26 weeks)
  const seen = new Set<string>();
  for (const h of hubs.data ?? []) for (const g of h.result.gems ?? []) {
    const k = `${g.kind}|${g.at}|${g.from_week}`;
    if (seen.has(k) || g.to_week < wk || g.from_week > wk + 13) continue;
    seen.add(k);
    const start = (g.from_week - 1) * 7 + 1, end = g.to_week * 7;
    rows.push({ key: `g${k}`, sort: start, date: { start, end }, title: `${g.kind}${g.from_week <= wk ? ' · now' : ''}`, badge: 'From your study',
      sub: `${g.at} · week ${g.from_week}${g.to_week > g.from_week ? ` to ${g.to_week}` : ''} · hub study of ${name(h.hub)}, week ${weekOf(Math.max(h.game_day, 1))}` });
  }
  for (const r of studies.data ?? []) if (r.gem_note && r.game_day > day - 13 * 7)
    rows.push({ key: `r${r.id}`, sort: 1e9 + (day - r.game_day), title: `${name(r.a)} – ${name(r.b)}`, badge: 'From your study', note: r.gem_note,
      sub: `route study, week ${weekOf(Math.max(r.game_day, 1))}` });
  for (const n of news.data ?? []) if (n.kind === 'gem' && n.game_day > day - 13 * 7)
    rows.push({ key: `n${n.id}`, sort: 2e9 + (day - n.game_day), title: n.body, badge: 'Rumour', sub: `in the news, week ${weekOf(Math.max(n.game_day, 1))}` });
  if (!rows.length) return null;
  const list = rows.sort((a, b) => a.sort - b.sort).slice(0, 7);
  return (
    <div className="card flush">
      <div className="card-title" style={{ padding: '14px 16px 0' }}><h2>Coming up</h2><span className="small muted">next 13 weeks</span></div>
      <div className="list">
        {list.map((x) => {
          const c = x.date ? calDate(x.date.start, world.start_date) : null;
          return (
            <div key={x.key} className="item" style={{ alignItems: 'flex-start' }}>
              {c ? <div className="datebox"><span>{c.m}</span><b>{c.d}</b></div> : <div className="datebox"><span>when</span><b>?</b></div>}
              <div className="grow">
                <div className="strong small">{x.badge && <><Badge tone={x.badge === 'Rumour' ? 'info' : 'accent'}>{x.badge}</Badge>{' '}</>}{x.title}</div>
                {x.note && <div className="small" style={{ marginTop: 2 }}>{x.note}</div>}
                {x.sub && <div className="tiny muted">{x.sub}</div>}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
