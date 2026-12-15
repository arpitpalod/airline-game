// The Admin screen's Storage card (migration 0055, spec 14.43): how full the database and the file storage are, and
// how the week-by-week rows are moving to files; since 0076 also the rows kept for city pairs, connections and the world. Game admins only (public.admin_storage refuses anyone else).
import { useQuery } from '@tanstack/react-query';
import { call } from '../../lib/api';
import { num, pct } from '../../lib/format';
import { Kpi } from '../../components/ui';

type Storage = {
  database_bytes: number; database_limit_bytes: number; history_bytes: number; history_rows: number; keep_weeks: number;
  files: number; files_rows: number; files_bytes: number; files_limit_bytes: number; last_file_at: string | null; ready_weeks: number;
  pairs_bytes?: number; pairs_rows?: number; pairs_keep_weeks?: number;
  fares_bytes?: number; fares_rows?: number; fares_keep_weeks?: number;   // 0082: which fare sold how many seats
};
const GB = 1024 * 1024 * 1024, MB = 1024 * 1024;
const mb = (b: number) => (b >= GB ? `${num(b / GB, b % GB === 0 ? 0 : 1)} GB` : b >= 10 * MB || b < 0.05 * MB ? `${num(b / MB)} MB` : `${num(b / MB, 1)} MB`);

export function StorageAdmin() {
  const s = useQuery({ queryKey: ['admin', 'storage'], queryFn: () => call<Storage>('admin_storage', {}), staleTime: 60_000 });
  if (!s.data) return null;
  const d = s.data, full = d.database_bytes / d.database_limit_bytes;
  return (
    <div className="card stack">
      <h2>Storage</h2>
      <div className="grid4-d">
        <Kpi label="Database" value={mb(d.database_bytes)} note={`${pct(full)} of ${mb(d.database_limit_bytes)}`} tone={full > 0.8 ? 'bad' : undefined} />
        <Kpi label="Routes, week by week" value={mb(d.history_bytes)} note={`${num(d.history_rows)} rows`} />
        {d.pairs_bytes != null && <Kpi label={d.fares_bytes != null ? 'City pairs, connections, fares' : 'City pairs and connections'} value={mb(d.pairs_bytes + (d.fares_bytes ?? 0))} note={`${num((d.pairs_rows ?? 0) + (d.fares_rows ?? 0))} rows`} />}
        <Kpi label="Moved to files" value={mb(d.files_bytes)} note={`${num(d.files)} files · ${mb(d.files_limit_bytes)} allowed`} />
      </div>
      <div className="tiny muted">Routes kept {num(d.keep_weeks)} weeks after flying{d.pairs_keep_weeks != null ? `, city pairs and connections ${num(d.pairs_keep_weeks)}` : ''}{d.fares_keep_weeks != null ? `, fares ${num(d.fares_keep_weeks)}` : ''} · {num(d.ready_weeks)} files waiting to be written</div>
    </div>
  );
}
