// Reads about the world: its own rules, the list of worlds, seats between countries, the airlines in it, news and events.
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../api';
import type { SectorInsight } from '../insights';
import type { Airline, GameEvent, FounderStatus, News, SeatRoom, Quarterly, World, WorldOption, DemandEvent } from '../types';
import { useGame } from './core';
import type { Ref } from './core';

/** A world's own game values that players may see (its money, banks and growth), to lay over the game's. */
export const useWorldParams = (id: string | undefined) =>
  useQuery({
    queryKey: ['world', id, 'params'], enabled: !!id, staleTime: 300_000,
    queryFn: async () => Object.fromEntries((await rows<{ key: string; num: number }>(
      supabase.from('world_params').select('key,num').eq('world_id', id!).eq('public', true))).map((p) => [p.key, Number(p.num)])),
  });

export const useWorldOptions = () =>
  useQuery({ queryKey: ['world_options'], staleTime: 600_000,
    queryFn: () => rows<WorldOption>(supabase.from('world_options').select('*').order('setting').order('sort')) });

/** Seats between countries in this world (0028), with the playing airline's own. */
export function useSeatRoom() {
  const { world, airline } = useGame();
  return useQuery({ queryKey: ['w', world.id, 'seat_room', airline.id, world.game_day],
    queryFn: () => call<SeatRoom[]>('seat_room', { p_world: world.id, p_airline: airline.id }) });
}

/** The seats between India and the country at a route's far end still free in this world (0028), or null where no limit
 *  applies. cap(seats, current) is the most round trips an aircraft of that many seats may fly there, as set_rotation
 *  allows: what it flies now, or what the free seats take on top. */
export function useSeatCap(ends: string[]) {
  const { ref } = useGame();
  const room = useSeatRoom();
  return seatCapOf(ref, room.data, ends);
}

export function seatCapOf(ref: Ref, room: SeatRoom[] | undefined, ends: string[]) {
  const far = ends.map((x) => ref.airport[x]).find((x) => x && !x.is_india);
  const r = far && ends.some((x) => ref.airport[x]?.is_india) ? room?.find((x) => x.country === far.country) : undefined;
  if (!r) return null;
  const free = Math.max(0, r.limit - r.used);
  return { name: r.name.replace(/^the /, ''), free, cap: (seats: number, current = 0) => Math.max(current, Math.floor((free + current * seats) / Math.max(1, seats))) };
}

export const useFounderStatus = () =>
  useQuery({ queryKey: ['founder_status'], queryFn: () => call<FounderStatus>('founder_status', {}) });

/** Every world, with its players (not computer-run) counted. */
export interface WorldEntry { world: World; players: number }

export const useWorldList = () =>
  useQuery({
    queryKey: ['worlds', 'list'], refetchInterval: 60_000,
    queryFn: async () => {
      const ws = await rows<World>(supabase.from('worlds').select('*').order('name'));
      const as = await rows<{ world_id: string }>(supabase.from('airlines').select('world_id').eq('is_ai', false));
      const n: Record<string, number> = {};
      for (const a of as) n[a.world_id] = (n[a.world_id] ?? 0) + 1;
      return ws.map((w): WorldEntry => ({ world: w, players: n[w.id] ?? 0 }));
    },
  });

export function useWorldAirlines() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'airlines'],
    queryFn: () => rows<Airline>(supabase.from('airlines').select('*').eq('world_id', world.id).order('name')),
  });
}

export function useNews(limit = 30) {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'news', limit, world.game_day],
    queryFn: () => rows<News>(supabase.from('news').select('*').eq('world_id', world.id).order('id', { ascending: false }).limit(limit)),
  });
}

export function useEvents() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'events', world.game_day],
    queryFn: () => rows<GameEvent>(supabase.from('events').select('*').eq('world_id', world.id).order('starts_day', { ascending: false }).limit(20)),
  });
}

export function useQuarterlies() {
  const { world } = useGame();
  const airlines = useWorldAirlines();
  const ids = (airlines.data ?? []).map((a) => a.id);
  return useQuery({
    queryKey: ['w', world.id, 'quarterly', ids.length, world.game_day],
    enabled: !!airlines.data,
    queryFn: () => (ids.length ? rows<Quarterly>(supabase.from('quarterly_reports').select('*').in('airline_id', ids).order('quarter', { ascending: false })) : Promise.resolve([])),
  });
}

export function useDemandEvents() {
  return useQuery({
    queryKey: ['demand_events'], staleTime: 600_000,
    queryFn: () => rows<DemandEvent>(supabase.from('demand_events').select('*').order('start_doy')),
  });
}

/** What works where: the last 13 flown weeks of the world's routes, by kind of sector, market shape and strategy. */
export function useSectorInsights() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'insights', world.game_day],
    queryFn: () => rows<SectorInsight>(supabase.from('sector_insights').select('*').eq('world_id', world.id)),
  });
}
