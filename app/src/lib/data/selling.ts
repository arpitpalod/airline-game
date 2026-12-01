// Selling ahead (migration 0019): strategies, each route's plan, network selling, where it sells, its flight weeks.
import { useQuery } from '@tanstack/react-query';
import { rows, supabase } from '../api';
import type { NetPlan, PosKey, PosOption, RoutePlan, RouteWeek, Strategy } from '../types';
import { useGame } from './core';

export function useStrategies() {
  return useQuery({
    queryKey: ['strategies'], staleTime: 60_000,
    queryFn: () => rows<Strategy>(supabase.from('rm_strategies').select('*').order('sort')),
  });
}

export function useRoutePlans() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_plans'],
    queryFn: async () => Object.fromEntries((await rows<RoutePlan>(supabase.from('route_plans').select('*').eq('airline_id', airline.id)))
      .map((p) => [p.route_id, p.strategy])) as Record<string, RoutePlan['strategy']>,
  });
}

/** Network selling per route (0039): on or off, the share of its fare a connection pays, the seats open to connections. */
export function useNetPlans() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_plans', 'network'],
    queryFn: async () => Object.fromEntries((await rows<NetPlan>(supabase.from('route_plans')
      .select('route_id,network,conn_pct,conn_share').eq('airline_id', airline.id)))
      .map((p) => [p.route_id, { ...p, conn_pct: Number(p.conn_pct), conn_share: Number(p.conn_share) }])) as Record<string, NetPlan>,
  });
}

/** Where each international route sells its tickets (0026). */
export function usePosOptions() {
  return useQuery({ queryKey: ['pos_options'], staleTime: 600_000, queryFn: () => rows<PosOption>(supabase.from('pos_options').select('*').order('sort')) });
}

export function useSellWhere() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_plans', 'sell_where'],
    queryFn: async () => Object.fromEntries((await rows<{ route_id: string; sell_where: PosKey }>(supabase.from('route_plans')
      .select('route_id,sell_where').eq('airline_id', airline.id))).map((p) => [p.route_id, p.sell_where])) as Record<string, PosKey>,
  });
}

/** A route's flight weeks: the last 13 flown and the 26 on sale. */
export function useRouteWeeks(routeId: string | undefined) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_weeks', routeId, world.game_day], enabled: !!routeId,
    queryFn: () => rows<RouteWeek>(supabase.from('route_weeks').select('*').eq('route_id', routeId!).order('week')),
  });
}

/** 0045 (finding 5): each route's last flown week, for the aircraft page */
export function useLastFlown(routeIds: string[]) {
  const { airline, world } = useGame();
  const wk = Math.floor(world.game_day / 7) + 1;   // the week now selling; flown weeks are before it
  return useQuery({
    queryKey: ['a', airline.id, 'last_flown', routeIds.join(','), world.game_day], enabled: routeIds.length > 0,
    queryFn: async () => {
      const r = await rows<RouteWeek>(supabase.from('route_weeks').select('*').in('route_id', routeIds).lt('week', wk + 1)
        .order('week', { ascending: false }).limit(routeIds.length * 3));
      const out: Record<string, RouteWeek> = {};
      for (const x of r) if (x.flown_e != null && !out[x.route_id]) out[x.route_id] = x;
      return out;
    },
  });
}
