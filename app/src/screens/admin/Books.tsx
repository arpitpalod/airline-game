// The Admin screen's "Do the books add up?" card (migration 0076, spec 14.65): the latest week of selling in this
// world, with the week-by-week rows kept for routes, connections, city pairs and the whole world checked against each
// other (public.admin_books; game admins only, read only). The rule behind each line: both sides are sums over that
// one week of selling; a line adds up when they differ by less than five in ten thousand. Since 0082 two more lines
// check the fare-by-fare record: its seats against the routes' bookings, and each fare times its seats against the money.
import { useQuery } from '@tanstack/react-query';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { num } from '../../lib/format';
import { Badge } from '../../components/ui';

type Line = { key: string; say: string; left: number; right: number; ok: boolean };
type Books = { sell_week: number | null; pairs?: number; looked?: number; booked?: number; counted_twice?: number; lines: Line[] };

export function BooksAdmin() {
  const { world } = useGame();
  const b = useQuery({ queryKey: ['admin', world.id, 'books'], queryFn: () => call<Books>('admin_books', { p_world: world.id }), staleTime: 60_000 });
  if (!b.data || b.data.sell_week == null) return null;
  const d = b.data, bad = d.lines.filter((l) => !l.ok).length;
  const top = d.counted_twice ?? 0, looked = d.looked ?? 0;
  return (
    <div className="card stack" data-admin="books">
      <div className="card-title">
        <h2>Do the books add up?</h2>
        <Badge tone={bad ? 'bad' : 'good'}>{bad ? `${bad} of ${d.lines.length} do not` : `Yes, all ${d.lines.length}`}</Badge>
      </div>
      <div className="small muted">Week {num(d.sell_week)} of selling · {num(d.pairs ?? 0)} city pairs on sale · {num(looked)} travellers looked · {num(d.booked ?? 0)} booked</div>
      <div className="stack" style={{ gap: 6 }}>
        {d.lines.map((l) => (
          <div key={l.key} className="small" data-books={l.key} data-ok={l.ok ? 'yes' : 'no'}>
            <span className={l.ok ? 'good' : 'bad-ink'}>{l.ok ? '✓' : '✗'}</span> {l.say}
            <div className="tiny muted num">{num(l.left)} against {num(l.right)}</div>
          </div>
        ))}
      </div>
      {top > 0 && looked > 0 && (
        <div className="tiny muted" data-books="on-top">Counted on top of those who looked: {num(top)} travellers, {num(100 * top / looked, 1)} in every 100</div>
      )}
    </div>
  );
}
