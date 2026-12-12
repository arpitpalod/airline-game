// One feed (refactor, merge E): the world's news, rumours of unusual demand, rival moves and world shocks (events)
// in one list, newest first, with filters. Used on Home (short) and on Leaderboard and news (long).
import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rows, supabase } from '../lib/api';
import { useEvents, useGame } from '../lib/data';
import { weekOf } from '../lib/format';
import type { GameEvent, News } from '../lib/types';
import { Badge, Seg } from './ui';

export const EVENT_TEXT: Record<string, string> = {
  fuel_shock: 'Fuel price shock', fx_swing: 'Currency weakens', engine_grounding: 'Engine problem grounds part of a fleet', airport_opening: 'New airport opens', duty_rules: 'Stricter pilot duty-time rules',
  airport_closed: 'Airport closed', airspace_closed: 'Airspace west of India closed', fare_cap: 'Fares capped',
};

export function eventText(e: GameEvent) {
  const p = e.payload ?? {};
  return (EVENT_TEXT[e.kind] ?? e.kind)
    + (e.kind === 'airport_opening' && p.city ? `: ${p.city as string}` : '')
    + ((e.kind === 'airport_closed' || e.kind === 'fare_cap') && p.airport ? `: ${p.airport as string}` : '');
}

type Filter = 'all' | 'rivals' | 'rumours' | 'shocks' | 'mine';
const RIVAL_KINDS = new Set(['rival', 'enter', 'leave', 'route', 'fleet', 'founded', 'administration']);
interface Item { key: string; day: number; badge?: { tone: 'info' | 'warn' | 'accent'; text: string }; body: string; until?: string; kinds: Filter[] }

function newsItem(n: News, mine: string): Item {
  const kinds: Filter[] = ['all'];
  if (n.kind === 'gem') kinds.push('rumours');
  if (n.kind === 'event') kinds.push('shocks');
  if (RIVAL_KINDS.has(n.kind) && n.airline_id !== mine) kinds.push('rivals');
  if (n.airline_id === mine) kinds.push('mine');
  return { key: `n${n.id}`, day: n.game_day, body: n.body, kinds,
    badge: n.kind === 'gem' ? { tone: 'info', text: 'Rumour' } : n.kind === 'event' ? { tone: 'warn', text: 'Shock' }
      : n.kind === 'call' ? { tone: 'accent', text: 'Your forecast' } : undefined };   // 0068: a forecast set by hand, once its week has flown
}

function eventItem(e: GameEvent): Item {
  const w = weekOf(e.starts_day), w2 = e.ends_day ? weekOf(e.ends_day) : null;
  return { key: `e${e.id}`, day: e.starts_day, body: eventText(e), kinds: ['all', 'shocks'], badge: { tone: 'warn', text: 'Shock' },
    until: w2 && w2 !== w ? `to week ${w2}` : undefined };
}

export function Feed({ limit = 40, title = 'News', more }: { limit?: number; title?: string; more?: boolean }) {
  const { airline } = useGame();
  const { world } = useGame();
  const [f, setF] = useState<Filter>('all');
  const events = useEvents();
  // each filter asks the server for its own latest lines (rows are readable as before: public ones and the airline's own)
  const news = useQuery({
    queryKey: ['w', world.id, 'feed', f, limit, world.game_day],
    queryFn: () => {
      let q = supabase.from('news').select('*').eq('world_id', world.id);
      if (f === 'mine') q = q.eq('airline_id', airline.id);
      if (f === 'rumours') q = q.eq('kind', 'gem');
      if (f === 'shocks') q = q.eq('kind', 'event');
      if (f === 'rivals') q = q.in('kind', [...RIVAL_KINDS]).neq('airline_id', airline.id);
      return rows<News>(q.order('id', { ascending: false }).limit(limit));
    },
  });
  // Most world events also write a news line the day they are announced, with the numbers: the feed shows that line once,
  // with the event's weeks, and lists an event on its own only when no news line came with it.
  const evs = events.data ?? [], nws = news.data ?? [];
  const evDays = new Map<number, GameEvent[]>();
  for (const e of evs) evDays.set(e.announced_day, [...(evDays.get(e.announced_day) ?? []), e]);
  const newsDays = new Set(nws.filter((n) => n.kind === 'event').map((n) => n.game_day));
  const items = [
    ...nws.map((n) => {
      const it = newsItem(n, airline.id), same = n.kind === 'event' ? evDays.get(n.game_day) : undefined;
      if (same?.length === 1) it.until = eventItem(same[0]).until;
      return it;
    }),
    ...(f === 'all' || f === 'shocks' ? evs.filter((e) => !newsDays.has(e.announced_day)).map(eventItem) : []),
  ]
    .filter((x) => x.kinds.includes(f))
    .sort((x, y) => y.day - x.day)
    .slice(0, limit);
  return (
    <div className="card flush">
      <div className="card-title" style={{ padding: '14px 16px 0' }}><h2>{title}</h2>{more && <Link to="/ranks" className="small">All news</Link>}</div>
      <div style={{ padding: '10px 16px 4px' }}>
        <Seg block value={f} onChange={(v) => setF(v as Filter)} options={[
          { value: 'all', label: 'All' }, { value: 'rivals', label: 'Rivals' }, { value: 'rumours', label: 'Rumours' },
          { value: 'shocks', label: 'Shocks' }, { value: 'mine', label: 'Yours' }]} />
      </div>
      <div className="list">
        {items.map((x) => (
          <div key={x.key} className="item small" style={{ alignItems: 'flex-start' }}>
            <span className="faint num" style={{ width: 58, flexShrink: 0 }}>Wk {weekOf(Math.max(x.day, 1))}</span>
            <span className="grow">{x.badge && <><Badge tone={x.badge.tone}>{x.badge.text}</Badge>{' '}</>}{x.body}{x.until ? <span className="tiny muted"> · {x.until}</span> : null}</span>
          </div>
        ))}
        {items.length === 0 && <div className="item small muted">{f === 'all' ? 'No news yet.' : 'Nothing here yet.'}</div>}
      </div>
    </div>
  );
}
