// The game's context (who is playing, which world and airline), reference data, and the reads made before a game opens.
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { createContext, useContext } from 'react';
import { rows, supabase } from '../api';
import type { AircraftType, Airline, Airport, Profile, World, Region } from '../types';

export interface Ref {
  types: AircraftType[]; type: Record<string, AircraftType>;
  airports: Airport[]; airport: Record<string, Airport>;
  param: Record<string, number>;
  regions: Record<string, Region>;   // 0037: each region's currency and levels
}

export async function loadRef(): Promise<Ref> {
  const [types, airports, params, regions] = await Promise.all([
    rows<AircraftType>(supabase.from('aircraft_types').select('*').order('sort')),
    rows<Airport>(supabase.from('airports').select('iata,city,country,region,is_india,lat,lon,pax_m,mass,biz_idx,tour_idx,runway_class,slot_cap,opens_day,home,seen_in').order('iata')),
    rows<{ key: string; num: number }>(supabase.from('game_params').select('key,num')),
    rows<Region>(supabase.from('regions').select('key,name,currency,symbol,unit_inr,style,price_level,fx_vol_mult,fx_event_mult')),
  ]);
  return {
    types, type: Object.fromEntries(types.map((t) => [t.id, t])),
    airports, airport: Object.fromEntries(airports.map((a) => [a.iata, a])),
    param: Object.fromEntries(params.map((p) => [p.key, Number(p.num)])),
    regions: Object.fromEntries(regions.map((r) => [r.key, r])),
  };
}

export const useRefData = (enabled: boolean) =>
  useQuery({ queryKey: ['ref'], queryFn: loadRef, staleTime: Infinity, gcTime: Infinity, enabled });

export interface Game {
  uid: string; email: string; airline: Airline; world: World; ref: Ref; profile: Profile | null;
  myAirlines: Airline[]; switchAirline: (id: string) => void;
  /** Found an airline in another world with this invite code (and the world, when known). */
  startJoin: (code: string, worldId?: string) => void;
}

export const GameContext = createContext<Game | null>(null);

export function useGame() {
  const g = useContext(GameContext);
  if (!g) throw new Error('useGame outside a game');
  return g;
}

export const useMyAirlines = (uid: string | undefined) =>
  useQuery({
    queryKey: ['me', uid, 'airlines'], enabled: !!uid,
    queryFn: () => rows<Airline>(supabase.from('airlines').select('*').eq('user_id', uid!).order('created_day')),
  });

export const useProfile = (uid: string | undefined) =>
  useQuery({
    queryKey: ['me', uid, 'profile'], enabled: !!uid,
    queryFn: async () => (await rows<Profile>(supabase.from('profiles').select('*').eq('user_id', uid!)))[0] ?? null,
  });

export const useWorldRow = (id: string | undefined) =>
  useQuery({
    queryKey: ['world', id], enabled: !!id, refetchInterval: 60_000,
    queryFn: async () => (await rows<World>(supabase.from('worlds').select('*').eq('id', id!)))[0],
  });

export const useAllWorlds = (enabled: boolean) =>
  useQuery({ queryKey: ['worlds'], enabled, queryFn: () => rows<World>(supabase.from('worlds').select('*').order('name')) });

export function useInvalidate() {
  const qc = useQueryClient();
  const { airline, world } = useGame();
  return () => Promise.all([
    qc.invalidateQueries({ queryKey: ['a', airline.id] }),
    qc.invalidateQueries({ queryKey: ['w', world.id] }),
    qc.invalidateQueries({ queryKey: ['world', world.id] }),
  ]);
}
