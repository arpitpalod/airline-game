// The Admin screen's card "Consultant firms" (migration 0080, spec 25.8): in this world, each firm's places taken, its
// price multiple this quarter, the fees it has taken, the reports it wrote and their AI cost in real dollars; and every
// hire (public.admin_firms, game admins only, read only); and each firm's knowledge bank across every world (0081).
import { useQuery } from '@tanstack/react-query';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { inr } from '../../lib/format';
import { Badge } from '../../components/ui';

type FirmRow = { key: string; name: string; band: string | null; seats: number | null; taken: number; mult: number;
  hires: number; fees_inr: number; reports: number; ai_usd: number;
  score: { cases: number; taken: number; judged: number; worked: number } | null; notes: number };   // 0081, every world
type HireRow = { id: string; airline: string; firm_name: string; area_name: string; months: number; price_inr: number;
  until_week: number; weeks_left: number; used: number; reports: number };
type View = { week: number; ai_month_share: number; firms: FirmRow[]; hires: HireRow[] };

export function FirmsAdmin() {
  const { world } = useGame();
  const v = useQuery({ queryKey: ['admin', world.id, 'firms'], queryFn: () => call<View>('admin_firms', { p_world: world.id }), staleTime: 60_000 });
  if (!v.data) return null;
  const d = v.data, booked = d.ai_month_share >= 0.8;
  return (
    <div className="card stack" data-admin="firms">
      <div className="card-title">
        <h2>Consultant firms</h2>
        <Badge tone={booked ? 'bad' : d.ai_month_share >= 0.5 ? 'warn' : 'good'}>AI budget {Math.round(100 * d.ai_month_share)}% used</Badge>
      </div>
      {d.firms.map((f) => (
        <div key={f.key} className="small" data-admin-firm={f.key} style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
          <span><b>{f.name}</b><span className="tiny muted"> · {f.band ?? 'own AI'} · {f.seats == null ? `${f.taken} clients` : `${f.taken} of ${f.seats} places`}{f.mult !== 1 ? ` · price ${f.mult > 1 ? '+' : '−'}${Math.round(100 * Math.abs(f.mult - 1))}%` : ''}</span></span>
          <span className="num">{inr(f.fees_inr)} · {f.reports} reports · ${Number(f.ai_usd).toFixed(2)}</span>
        </div>
      ))}
      {d.firms.filter((f) => f.score && f.score.cases > 0).map((f) => (
        <div key={`k${f.key}`} className="tiny muted" data-admin-firm-book={f.key}>
          {f.name}, all worlds: {f.score!.cases} cases · {f.score!.taken} taken · {f.score!.worked} of {f.score!.judged} worked · {f.notes} market notes
        </div>
      ))}
      {d.hires.length > 0 && <div className="tiny muted" style={{ borderTop: '1px solid var(--line)', paddingTop: 6 }}>Hires</div>}
      {d.hires.slice(0, 12).map((h) => (
        <div key={h.id} className="tiny" data-admin-hire={h.airline} style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
          <span>{h.airline} · {h.firm_name} · {h.area_name} · {h.months} mo</span>
          <span className="num">{inr(h.price_inr)} · {h.weeks_left > 0 ? `${h.weeks_left} wk left` : `ended wk ${h.until_week}`}{h.reports > 0 ? ` · ${h.used}/${h.reports}` : ''}</span>
        </div>
      ))}
    </div>
  );
}
