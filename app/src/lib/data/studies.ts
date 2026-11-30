// Route studies (0012) and hub and route studies (0040) the airline paid for.
import { useQuery } from '@tanstack/react-query';
import { rows, supabase } from '../api';
import { useGame } from './core';

export interface RouteStudy {
  id: number; airline_id: string; a: string; b: string; game_day: number; depth: 'quick' | 'full'; carriers: number;
  flying_lo: number | null; flying_hi: number | null; turned_lo: number | null; turned_hi: number | null;
  lf_lo: number | null; lf_hi: number | null; untapped_lo: number | null; untapped_hi: number | null;
  biz_share: number | null; lei_share: number | null; bud_share: number | null; next_qtr: number | null;
  /** 0041: unusual demand ahead on the market (a gem) */
  gem_note?: string | null;
}

export function useStudies() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'studies'],
    queryFn: () => rows<RouteStudy>(supabase.from('route_studies').select('*').eq('airline_id', airline.id).order('id', { ascending: false })),
  });
}

/** Hub and route studies the airline paid for (0040), newest first. */
export interface HubStudy {
  id: number; airline_id: string; hub: string; game_day: number; cost_inr: number;
  result: {
    hub: string; width: number;
    spokes: { x: string; km: number; intl: boolean; own_wk: number; conn_wk: number; carriers: number; yours: boolean; network: boolean; suggested: boolean }[];
    markets: { a: string; b: string; conn_wk: number; detour: number; nonstops: number; outside: boolean }[];
    now: { spokes: number; conn_wk: number }; suggested: { spokes: string[]; conn_wk: number };
    rivals: { flying: number; connecting: number };
    /** 0041: gems at the hub and on its routes in the next 26 weeks */
    gems?: { kind: string; at: string; from_week: number; to_week: number }[];
  };
}

export function useHubStudies() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'hub_studies'],
    queryFn: () => rows<HubStudy>(supabase.from('hub_studies').select('*').eq('airline_id', airline.id).order('id', { ascending: false })),
  });
}
