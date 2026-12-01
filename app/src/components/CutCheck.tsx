// What a schedule change would cut from flights already sold, before you make it (0045; playtest findings 6 and 7).
// CutNote shows a quote; useCutGuard asks the server first and, when the change would cut sold flights, shows the
// flights, passengers and money in a sheet and goes ahead only when you confirm.
import { useQuery } from '@tanstack/react-query';
import { Fragment, useState, type ReactNode } from 'react';
import { call } from '../lib/api';
import { useGame } from '../lib/data';
import { inr, num } from '../lib/format';
import type { CutQuote } from '../lib/types';
import { Button, Sheet } from './ui';

export type CutArgs = { kind: 'rotation' | 'refit' | 'remove'; aircraft: string; route?: string; trips?: number; econ?: number; biz?: number };

export function fetchCut(airline: string, a: CutArgs) {
  return call<CutQuote>('cut_quote', { p_airline: airline, p_aircraft: a.aircraft, p_kind: a.kind, p_route: a.route ?? null,
    p_trips: a.trips ?? null, p_seats_econ: a.econ ?? null, p_seats_biz: a.biz ?? null });
}

/** does the change touch passengers who have bought tickets? */
export const cuts = (c: CutQuote | undefined) => !!c && (c.pax > 0 || c.flights_notice > 0);

export function CutNote({ c, verb = 'This change' }: { c: CutQuote; verb?: string }) {
  const { ref } = useGame();
  if (!cuts(c)) return <p className="small muted">No flights already sold are cut.</p>;
  const name = (x: string) => ref.airport[x]?.city ?? x;
  return (
    <div className="stack" style={{ gap: 6 }}>
      <p className="small"><strong>{verb} cancels {num(c.flights)} flights already on sale</strong>{c.first_week ? ` from week ${c.first_week}` : ''}:
        {' '}{num(c.pax)} booked {c.pax === 1 ? 'passenger loses a seat and is' : 'passengers lose their seats and are'} refunded {inr(c.refund_inr)}.
        {c.comp_inr > 0 ? <> {num(c.pax_notice)} of them fly within {c.notice_days === 1 ? 'a day' : `${num(c.notice_days)} days`}, so they also get {inr(c.comp_inr)} in compensation, a cost.</> : null}</p>
      {c.routes.length > 1 && (
        <div className="kv small">
          {c.routes.map((r) => <Fragment key={r.route_id}><span>{name(r.origin)} – {name(r.dest)}</span><span>{num(r.flights)} flights · {num(r.pax)} passengers</span></Fragment>)}
        </div>
      )}
      <p className="tiny muted">Cancelled flights also lower your brand. An estimate: bookings keep moving until the flights go.</p>
    </div>
  );
}

/** the quote for a change shown on the page (a refit, a return) */
export function useCut(a: CutArgs | null) {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'cut', world.game_day, a], enabled: !!a,
    queryFn: () => fetchCut(airline.id, a!),
  });
}

/** for a change made with one tap (round trips on a route): ask the server, and confirm only if it cuts sold flights */
export function useCutGuard() {
  const { airline } = useGame();
  const [pending, setPending] = useState<{ c: CutQuote; go: () => void; title: string } | null>(null);
  const [checking, setChecking] = useState(false);
  const guard = async (a: CutArgs, go: () => void, title = 'Cancel flights already sold?') => {
    setChecking(true);
    try {
      const c = await fetchCut(airline.id, a);
      if (cuts(c)) setPending({ c, go, title }); else go();
    } catch { go(); }   // the action itself still checks everything
    finally { setChecking(false); }
  };
  const sheet: ReactNode = pending && (
    <Sheet title={pending.title} onClose={() => setPending(null)}>
      <div className="stack">
        <CutNote c={pending.c} />
        <Button kind="danger-solid" block onClick={() => { const g = pending.go; setPending(null); g(); }}>Go ahead and cancel them</Button>
        <Button kind="secondary" block onClick={() => setPending(null)}>Keep the flights</Button>
      </div>
    </Sheet>
  );
  return { guard, sheet, checking };
}
