// Selling ahead (migration 0019): strategies, each route's plan, network selling, where it sells, its flight weeks.
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../api';
import type { AirlineRm, ChairData, ChairPoint, ChairWeeks, ConnOption, NetPlan, PosKey, PosOption, PriceTest, QuickWinsData, RoutePlan, RouteWeek, Strategy, Autopilot } from '../types';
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

/** The named connection settings (0069). */
export function useConnOptions() {
  return useQuery({ queryKey: ['conn_options'], staleTime: 600_000, queryFn: async () => (await rows<ConnOption>(supabase.from('conn_options').select('*').order('sort')))
    .map((o) => ({ ...o, conn_pct: o.conn_pct == null ? null : Number(o.conn_pct), conn_share: o.conn_share == null ? null : Number(o.conn_share) })) });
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

/** A route's flight weeks: the last 14 flown and those on sale (26 weeks ahead, 52 under the second RM engine). */
export function useRouteWeeks(routeId: string | undefined) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'route_weeks', routeId, world.game_day], enabled: !!routeId,
    // the last 14 flown weeks and everything on sale (a season's flown weeks, each with its booking curve, are not needed)
    queryFn: () => rows<RouteWeek>(supabase.from('route_weeks').select('*').eq('route_id', routeId!)
      .gte('week', Math.max(1, Math.floor(world.game_day / 7) - 13)).order('week')),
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

/** 0052: the network's RM levers (null until set: Balanced, Standard overbooking, Saver closes 7 days before). */
export function useAirlineRm() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'airline_rm'],
    queryFn: async () => (await rows<AirlineRm>(supabase.from('airline_rm').select('*').eq('airline_id', airline.id)))[0] ?? null,
  });
}

/** 0058: the quick wins a new airline has left, and what each is worth. */
export function useQuickWins() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'quick_wins', world.game_day], enabled: world.rm === 'v2' && world.selling,
    queryFn: () => call<QuickWinsData>('quick_wins', { p_airline: airline.id }),
  });
}

/** 0060: the CEO's chair for one of the airline's markets. */
export function useChair(routeId: string | undefined) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'chair', routeId ?? null, world.game_day], enabled: !!routeId && world.rm === 'v2' && world.selling,
    queryFn: () => call<ChairData>('chair', { p_airline: airline.id, p_route: routeId }),
  });
}

/** 0061: the flight weeks on sale for one market, as the chair's calendar shows them. */
export function useChairWeeks(routeId: string | undefined) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'chairWeeks', routeId ?? null, world.game_day], enabled: !!routeId && world.rm === 'v2' && world.selling,
    queryFn: () => call<ChairWeeks>('chair_weeks', { p_airline: airline.id, p_route: routeId }),
  });
}

/** 0061: the chosen flight weeks' bookings and fare by weeks before they fly. */
export function useChairPicture(routeId: string | undefined, weeks: number[]) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'chairPicture', routeId ?? null, weeks.join(','), world.game_day], enabled: !!routeId && weeks.length > 0,
    queryFn: () => call<ChairPoint[]>('chair_picture', { p_airline: airline.id, p_route: routeId, p_weeks: weeks }),
  });
}

/** 0066: autopilot's health and what it is doing, on one route or on every open route (least known first). */
export function useAutopilot(routeId?: string) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'autopilot', routeId ?? 'all', world.game_day], enabled: world.rm === 'v2' && world.selling,
    queryFn: () => call<Autopilot>('autopilot', { p_airline: airline.id, p_route: routeId ?? null }),
  });
}

/** 0063: where one route stands with a price test, and what one would cost. */
export function usePriceTest(routeId: string | undefined) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'priceTest', routeId ?? null, world.game_day], enabled: !!routeId && world.rm === 'v2' && world.selling,
    queryFn: () => call<PriceTest>('price_test', { p_airline: airline.id, p_route: routeId }),
  });
}
