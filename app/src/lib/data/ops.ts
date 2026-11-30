// Ops (migration 0023): maintenance plans, operating styles, the airline's choices, benchmarks and the preview.
import { useQuery } from '@tanstack/react-query';
import { call, rows, supabase } from '../api';
import type { AirlineOps, CostBenchmark, MaintPlan, OpStyle, OpsPreview } from '../types';
import { useGame } from './core';

export function useMaintPlans() {
  return useQuery({ queryKey: ['maint_plans'], staleTime: 600_000, queryFn: () => rows<MaintPlan>(supabase.from('maint_plans').select('*').order('sort')) });
}

export function useOpStyles() {
  return useQuery({ queryKey: ['op_styles'], staleTime: 600_000, queryFn: () => rows<OpStyle>(supabase.from('op_styles').select('*').order('sort')) });
}

export function useAirlineOps() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'airline_ops'],
    queryFn: async () => (await rows<AirlineOps>(supabase.from('airline_ops').select('*').eq('airline_id', airline.id)))[0] ?? null,
  });
}

/** Minutes the airline's operating style adds to every turnaround (negative for quick turns). */
export function useTurnDelta() {
  const ops = useAirlineOps();
  const styles = useOpStyles();
  return Number(styles.data?.find((s) => s.key === ops.data?.op_style)?.turn_delta_min ?? 0);
}

export function useCostBenchmarks() {
  const { world } = useGame();
  return useQuery({
    queryKey: ['w', world.id, 'cost_benchmarks', world.game_day],
    queryFn: () => rows<CostBenchmark>(supabase.from('cost_benchmarks').select('*').eq('world_id', world.id)),
  });
}

export function useOpsPreview() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'ops_preview', world.game_day],
    queryFn: () => call<OpsPreview>('ops_preview', { p_airline: airline.id }),
  });
}
