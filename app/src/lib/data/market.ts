// Reads about markets and aircraft: traffic between airports, rivals on them, the aircraft market and lessor pool.
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../api';
import { pairKey } from '../game';
import type { Aircraft, Airline, Layout, Market, MarketQuote, Rotation, Route, MarketMove, MarketWatch } from '../types';
import { useWorldAirlines } from './worlds';
import { useGame } from './core';

/** Markets touching any of these airports (each airport has at most 161). */
export function useMarketsFrom(iatas: string[]) {
  const key = [...new Set(iatas)].sort();
  return useQuery({
    queryKey: ['markets', key.join(',')], enabled: key.length > 0, staleTime: Infinity,
    queryFn: async () => {
      const [a, b] = await Promise.all([
        rows<Market>(supabase.from('markets').select('*').in('a', key)),
        rows<Market>(supabase.from('markets').select('*').in('b', key)),
      ]);
      const m: Record<string, Market> = {};
      for (const x of [...a, ...b]) m[pairKey(x.a, x.b)] = x;
      return m;
    },
  });
}

export interface Rival { route: Route; airline: Airline | undefined; weekly: number; seatsWeek: number }

/** Every airline's open routes between these airports, with weekly round trips and seats. */
export function useRivals(iatas: string[]) {
  const { world } = useGame();
  const key = [...new Set(iatas)].sort();
  const airlines = useWorldAirlines();
  return useQuery({
    queryKey: ['w', world.id, 'rivals', key.join(','), world.game_day], enabled: key.length > 1 && !!airlines.data,
    queryFn: async () => {
      const routes = await rows<Route>(supabase.from('routes').select('*').eq('world_id', world.id).eq('status', 'open')
        .in('origin', key).in('dest', key));
      const rot = routes.length ? await rows<Rotation>(supabase.from('rotations').select('*').in('route_id', routes.map((r) => r.id))) : [];
      const acIds = [...new Set(rot.map((r) => r.aircraft_id))];
      const ac = acIds.length ? await rows<Aircraft>(supabase.from('aircraft').select('id,seats_econ,seats_biz,status').in('id', acIds)) : [];
      const seats = Object.fromEntries(ac.map((a) => [a.id, a]));
      const byId = Object.fromEntries((airlines.data ?? []).map((a) => [a.id, a]));
      const out: Record<string, Rival[]> = {};
      for (const r of routes) {
        const mine = rot.filter((x) => x.route_id === r.id);
        const weekly = mine.reduce((s, x) => s + x.weekly_trips, 0);
        const seatsWeek = mine.reduce((s, x) => s + x.weekly_trips * 2 * ((seats[x.aircraft_id]?.seats_econ ?? 0) + (seats[x.aircraft_id]?.seats_biz ?? 0)), 0);
        (out[pairKey(r.origin, r.dest)] ??= []).push({ route: r, airline: byId[r.airline_id], weekly, seatsWeek });
      }
      return out;
    },
  });
}

export function useAircraftMarket() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'aircraft_market', world.game_day],
    queryFn: () => call<MarketQuote[]>('aircraft_market', { p_world: world.id }),
  });
}

export function usePool() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'pool', world.game_day],
    queryFn: () => rows<Aircraft>(supabase.from('aircraft').select('*').eq('world_id', world.id).eq('status', 'pool').order('built_day', { ascending: false })),
  });
}

export function useLayout(type: string, bizRows: number, bizPitch: number | null, econPitch: number) {
  return useQuery({
    queryKey: ['layout', type, bizRows, bizPitch, econPitch], staleTime: Infinity, placeholderData: (p) => p,
    queryFn: async () => (await call<Layout[]>('layout_calc', { p_type: type, p_biz_rows: bizRows, p_biz_pitch: bizRows ? bizPitch : null, p_econ_pitch: econPitch }))[0],
  });
}

/** What every airline offers on one market, and what changed lately. */
export function useMarketWatch(a: string | undefined, b: string | undefined) {
  const { world } = useGame();
  const [x, y] = [a ?? '', b ?? ''].sort();
  return useQuery({
    queryKey: ['w', world.id, 'watch', x, y, world.game_day], enabled: !!a && !!b,
    queryFn: async () => ({
      watch: await rows<MarketWatch>(supabase.from('market_watch').select('*').eq('world_id', world.id).eq('a', x).eq('b', y)),
      moves: await rows<MarketMove>(supabase.from('market_moves').select('*').eq('world_id', world.id).eq('a', x).eq('b', y)
        .order('week', { ascending: false }).limit(20)),
    }),
  });
}
