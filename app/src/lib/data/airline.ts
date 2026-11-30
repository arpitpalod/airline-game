// Reads of the player's own airline: money, fleet, bases, routes, results, extras, pilots.
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../api';
import type { Aircraft, AircraftDaily, Airline, AirlineDaily, Base, Finance, Rotation, Route, RouteDaily, Terms, Txn, AirlineWeek } from '../types';
import { useGame } from './core';

/** What an action would cost before it is taken (public.price_quote, 0033): 'return' and 'ferry' for an aircraft (ferry to
 *  the base in text), 'close_route' for a route, 'wet' for the wet lessors of a type (in text). */
export function useQuote<T = Record<string, number | null>>(kind: 'return' | 'ferry' | 'close_route' | 'wet', id?: string | null, text?: string | null, enabled = true) {
  const { world, airline } = useGame();
  return useQuery({ queryKey: ['w', world.id, 'quote', airline.id, kind, id ?? '', text ?? '', world.game_day], enabled,
    queryFn: () => call<T>('price_quote', { p_airline: airline.id, p_kind: kind, p_id: id ?? null, p_text: text ?? null }) });
}

export function useFinance() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'finance'],
    queryFn: async () => (await rows<Finance>(supabase.from('airline_finance').select('*').eq('airline_id', airline.id)))[0],
  });
}

export function useAirlineRow() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'row'], initialData: airline,
    queryFn: async () => (await rows<Airline>(supabase.from('airlines').select('*').eq('id', airline.id)))[0],
  });
}

export interface FleetItem extends Aircraft { terms: Terms | null }

export function useFleet() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'fleet'],
    queryFn: async () => {
      const [ac, terms] = await Promise.all([
        rows<Aircraft>(supabase.from('aircraft').select('*').eq('airline_id', airline.id).order('reg')),
        rows<Terms>(supabase.from('aircraft_terms').select('*').eq('airline_id', airline.id)),
      ]);
      const t = Object.fromEntries(terms.map((x) => [x.aircraft_id, x]));
      return ac.filter((a) => a.status !== 'returned').map((a) => ({ ...a, terms: t[a.id] ?? null })) as FleetItem[];
    },
  });
}

export function useBases() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'bases'],
    queryFn: () => rows<Base>(supabase.from('bases').select('*').eq('airline_id', airline.id).order('opened_day')),
  });
}

export function useRoutes() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'routes'],
    queryFn: async () => {
      const routes = await rows<Route>(supabase.from('routes').select('*').eq('airline_id', airline.id).eq('status', 'open').order('opened_day'));
      const rot = routes.length
        ? await rows<Rotation>(supabase.from('rotations').select('*').in('route_id', routes.map((r) => r.id)))
        : [];
      return { routes, rotations: rot };
    },
  });
}

export function useAirlineDaily(days = 28) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'daily', days, world.game_day],
    queryFn: () => rows<AirlineDaily>(supabase.from('airline_daily').select('*').eq('airline_id', airline.id)
      .gte('game_day', Math.max(0, world.game_day - days + 1)).order('game_day')),
  });
}

export function useRouteDaily() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_daily', world.game_day],
    queryFn: () => rows<RouteDaily>(supabase.from('route_daily').select('*').eq('airline_id', airline.id)
      .gte('game_day', Math.max(0, world.game_day - 27)).order('game_day')),
  });
}

export function useTxns() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'txns'],
    queryFn: () => rows<Txn>(supabase.from('transactions').select('*').eq('airline_id', airline.id).order('id', { ascending: false }).limit(60)),
  });
}

export interface AncProduct { id: string; name: string; sort: number; ref_share: number; takeup: number; inc_use: number; cost_share: number; w_biz: number; w_lei: number; w_bud: number }

export interface AirlineExtra { airline_id: string; product_id: string; included: boolean; price_mult: number }

export function useExtras() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'extras'],
    queryFn: async () => {
      const [products, mine] = await Promise.all([
        rows<AncProduct>(supabase.from('ancillary_products').select('*').order('sort')),
        rows<AirlineExtra>(supabase.from('airline_extras').select('*').eq('airline_id', airline.id)),
      ]);
      return { products, mine: Object.fromEntries(mine.map((m) => [m.product_id, m])) as Record<string, AirlineExtra> };
    },
  });
}

export interface PilotFamily { id: string; name: string; sort: number; pay_c_inr_day: number; pay_f_inr_day: number; pool_c: number; pool_f: number }

export interface AirlinePilots { airline_id: string; family: string; captains: number; fos: number; expats: number; need: number }

export interface PilotMarket { world_id: string; family: string; captains: number; fos: number; pay_index: number }

export function usePilots() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'pilots'],
    queryFn: async () => {
      const [families, crews, market] = await Promise.all([
        rows<PilotFamily>(supabase.from('pilot_families').select('*').order('sort')),
        rows<AirlinePilots>(supabase.from('airline_pilots').select('*').eq('airline_id', airline.id)),
        rows<PilotMarket>(supabase.from('pilot_market').select('*').eq('world_id', world.id)),
      ]);
      return { families, crews: Object.fromEntries(crews.map((c) => [c.family, c])) as Record<string, AirlinePilots>,
               market: Object.fromEntries(market.map((m) => [m.family, m])) as Record<string, PilotMarket> };
    },
  });
}

export function useAircraftDaily() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'aircraft_daily', world.game_day],
    queryFn: () => rows<AircraftDaily>(supabase.from('aircraft_daily').select('*').eq('airline_id', airline.id)
      .gte('game_day', Math.max(0, world.game_day - 6)).order('game_day')),
  });
}

/** Ticket money week by week (last 13 weeks). */
export function useAirlineWeeks() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'airline_weeks', world.game_day],
    queryFn: () => rows<AirlineWeek>(supabase.from('airline_weeks').select('*').eq('airline_id', airline.id)
      .gte('week', Math.max(1, Math.floor(world.game_day / 7) - 12)).order('week')),
  });
}
