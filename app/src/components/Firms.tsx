// Consultant firms (migration 0080, spec 25.8): the hire card on the Consultant screen. Each firm with its price a month
// (a share of the last 28 days' revenue; the whole airline twice that), how many of its seats in this world are taken,
// and what it is known for; a hire for 1, 3 or 6 months paid in full at once. Independent opens a door to the airline's
// books for the player's own AI; its key is shown once. Each firm's record (0081): its reports, and how many of the moves
// it advised worked 13 weeks after they were taken. Every figure comes from public.firm_offer.
import { useQuery } from '@tanstack/react-query';
import { useState, type CSSProperties } from 'react';
import { call } from '../lib/api';
import { useGame } from '../lib/data';
import { inr } from '../lib/format';
import { useAction, useToast } from './toast';
import { Badge, Button, Seg, Sheet } from './ui';

export interface Hire {
  id: string; firm: string; firm_name: string; area: string | null; area_name: string; months: number; price_inr: number;
  from_week: number; until_week: number; weeks_left: number; reports: number; used: number; left: number; door_open: boolean;
}
interface Firm {
  key: string; name: string; line: string; strong_in: string[]; reports_month: number; models: string[] | null;
  seats: number | null; taken: number; mult: number; month_area_inr: number; month_whole_inr: number; why_not: string | null;
  score: Score | null;   // 0081: its record across every world (none for Independent)
}
interface Offer {
  on: boolean; admin: boolean; revenue_28d: number; min_revenue_28d: number; big_enough: boolean;
  hire: Hire | null; independent: Hire | null; areas: { key: string; name: string; line: string }[]; firms: Firm[];
}
type Door = { key: string; address: string };
// 0081: a firm's record across every world: its advice judged 13 weeks after the airline took it, against the middle airline
type Score = { reports: number; cases: number; taken: number; judged: number; worked: number; average_inr: number | null };
const record = (r: Score) => r.reports === 0 ? 'New: no record yet'
  : `Record: ${r.reports} report${r.reports > 1 ? 's' : ''} · ${r.judged === 0 ? 'no advice judged yet'
    : `${r.worked} of ${r.judged} moves worked · average ${Number(r.average_inr) >= 0 ? '+' : '−'}${inr(Math.abs(Number(r.average_inr)))}`}`;

export function useOffer() {
  const { airline, world } = useGame();
  return useQuery({ queryKey: ['a', airline.id, 'firm_offer', world.game_day], queryFn: () => call<Offer>('firm_offer', { p_airline: airline.id }) });
}

const row: CSSProperties = { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 };
const KNOWN: Record<string, string> = { whole: 'Whole airline', commercial: 'Commercial', operations: 'Operations', finance: 'Finance', customer: 'Customer' };

/** The firm hired now: its area, reports left, weeks left; ending early pays nothing back. */
export function HiredCard({ h }: { h: Hire }) {
  const { airline } = useGame();
  const { run, busy } = useAction();
  const [sure, setSure] = useState(false);
  return (
    <div className="stack" style={{ gap: 4 }} data-hire={h.firm}>
      <div style={row}><b>{h.firm_name}</b><Badge tone="info">{h.area_name}</Badge></div>
      <div className="small muted">{h.left} of {h.reports} reports left · until week {h.until_week} ({h.weeks_left} weeks)</div>
      <div><Button size="sm" kind="ghost" onClick={() => setSure(true)}>End early</Button></div>
      {sure && (
        <Sheet title={`End ${h.firm_name}'s hire?`} onClose={() => setSure(false)}>
          <div className="stack">
            <p>Nothing is paid back. {h.left > 0 ? `${h.left} reports go unused.` : ''}</p>
            <Button block kind="danger" busy={busy === 'end'} onClick={async () => {
              if (await run('end', () => call('end_hire', { p_airline: airline.id, p_hire: h.id }), 'Hire ended') !== undefined) setSure(false);
            }}>End it</Button>
          </div>
        </Sheet>
      )}
    </div>
  );
}

/** Every firm on offer, for an airline without one; and Independent's door. */
export function FirmsCard() {
  const offer = useOffer();
  const [pick, setPick] = useState<Firm | null>(null);
  const o = offer.data;
  if (!o || !o.on) return null;
  const firms = o.firms.filter((f) => (f.key === 'independent' ? !o.independent : !o.hire));
  return (
    <div className="card stack" data-firms>
      <div className="card-title"><h2>Hire a consultant</h2>{o.admin && <Badge tone="accent">Admin test</Badge>}</div>
      {!o.big_enough && (
        <div className="small" data-firms-small>Firms take airlines with {inr(o.min_revenue_28d)}+ of revenue over 28 days · yours: {inr(o.revenue_28d)}</div>
      )}
      {o.independent && <DoorCard h={o.independent} />}
      {firms.map((f) => {
        const full = f.seats != null && f.taken >= f.seats;
        return (
          <div key={f.key} className="stack" style={{ gap: 2, borderTop: '1px solid var(--line)', paddingTop: 8 }} data-firm={f.key}>
            <div style={row}>
              <span><b>{f.name}</b>{f.strong_in.length > 0 && <span className="tiny muted"> · known for {f.strong_in.map((k) => KNOWN[k] ?? k).join(', ')}</span>}</span>
              <span className="num small">{inr(f.key === 'independent' ? f.month_whole_inr : f.month_area_inr)} a month</span>
            </div>
            <div className="tiny muted">{f.line}</div>
            {f.score && <div className="tiny" data-firm-score={f.key}>{record(f.score)}</div>}
            <div style={row}>
              <span className="tiny muted">
                {f.seats == null ? 'No limit on clients' : full ? 'Full' : `${f.seats - f.taken} of ${f.seats} places free`}
                {f.reports_month > 0 ? ` · ${f.reports_month} report${f.reports_month > 1 ? 's' : ''} a month` : ''}
                {f.mult < 1 ? ` · ${Math.round(100 * (1 - f.mult))}% off this quarter` : f.mult > 1 ? ` · ${Math.round(100 * (f.mult - 1))}% dearer this quarter` : ''}
              </span>
              {f.why_not ? <span className="tiny muted">{f.why_not}</span>
                : <Button size="sm" kind="secondary" disabled={!o.big_enough} onClick={() => setPick(f)}>Hire</Button>}
            </div>
          </div>
        );
      })}
      {pick && <HireSheet f={pick} o={o} onClose={() => setPick(null)} />}
    </div>
  );
}

function HireSheet({ f, o, onClose }: { f: Firm; o: Offer; onClose: () => void }) {
  const { airline } = useGame();
  const { run, busy } = useAction();
  const own = f.key === 'independent';
  const [area, setArea] = useState<string>(own ? 'whole' : 'commercial');
  const [months, setMonths] = useState<'1' | '3' | '6'>('1');
  const [door, setDoor] = useState<Door | null>(null);
  const m = Number(months), month = area === 'whole' ? f.month_whole_inr : f.month_area_inr;
  if (door) return <KeySheet door={door} onClose={onClose} />;
  return (
    <Sheet title={`Hire ${f.name}`} onClose={onClose}>
      <div className="stack" data-hire-sheet={f.key}>
        {!own && (
          <>
            <div className="row" style={{ flexWrap: 'wrap', gap: 6 }} role="tablist">
              {[...o.areas.map((a) => ({ value: a.key, label: a.name })), { value: 'whole', label: 'Whole airline' }].map((x) => (
                <Button key={x.value} size="sm" kind={x.value === area ? 'primary' : 'secondary'} onClick={() => setArea(x.value)}>{x.label}</Button>
              ))}
            </div>
            <div className="tiny muted">{area === 'whole' ? 'Every department · twice the price' : o.areas.find((a) => a.key === area)?.line}</div>
          </>
        )}
        <Seg block value={months} onChange={setMonths} options={[{ value: '1', label: '1 month' }, { value: '3', label: '3 months' }, { value: '6', label: '6 months' }]} />
        <div style={row}><span>Paid now</span><b className="num" data-hire-price>{inr(month * m)}</b></div>
        <div className="tiny muted">
          {m * 4} game weeks{own ? ' · your own AI reads the books' : ` · ${f.reports_month * m} reports`} · nothing back if ended early · longer keeps the price and the place
        </div>
        <Button block busy={busy === 'hire'} onClick={async () => {
          const r = await run('hire', () => call<Hire & { door?: Door | null }>('hire_firm',
            { p_airline: airline.id, p_firm: f.key, p_area: area === 'whole' ? null : area, p_months: m }), `${f.name} hired`);
          if (r === undefined) return;
          if (r.door) setDoor(r.door); else onClose();
        }}>Hire for {inr(month * m)}</Button>
      </div>
    </Sheet>
  );
}

/** Independent's door, shown once when made: the address and the key for the player's own AI. */
function KeySheet({ door, onClose }: { door: Door; onClose: () => void }) {
  const toast = useToast();
  return (
    <Sheet title="Your door is open" onClose={onClose}>
      <div className="stack" data-door-made>
        {([['Address', door.address], ['Key', door.key]] as const).map(([label, value]) => (
          <div key={label} style={row}>
            <input className="input" readOnly aria-label={label} value={value} onFocus={(e) => e.target.select()} style={{ flex: 1 }} />
            <Button kind="secondary" onClick={async () => {
              try { await navigator.clipboard.writeText(value); toast(`${label} copied`); } catch { toast('Select it and copy', 'error'); }
            }}>Copy</Button>
          </div>
        ))}
        <div className="tiny muted">Shown once · add it to your AI as a connector · whoever holds the key reads your airline</div>
        <Button block onClick={onClose}>Done</Button>
      </div>
    </Sheet>
  );
}

function DoorCard({ h }: { h: Hire }) {
  const { airline } = useGame();
  const { run, busy } = useAction();
  const [door, setDoor] = useState<Door | null>(null);
  return (
    <div className="stack" style={{ gap: 4 }} data-independent>
      <div style={row}><b>Your own AI</b><Badge tone={h.door_open ? 'good' : 'warn'}>{h.door_open ? 'Door open' : 'Door closed'}</Badge></div>
      <div className="small muted">until week {h.until_week} ({h.weeks_left} weeks)</div>
      <div className="row" style={{ gap: 8 }}>
        <Button size="sm" kind="secondary" busy={busy === 'key'} onClick={async () => {
          const r = await run('key', () => call<Door>('hire_new_key', { p_airline: airline.id }), 'New key made: the old one has stopped');
          if (r) setDoor(r);
        }}>New key</Button>
        <Button size="sm" kind="ghost" busy={busy === 'close'} onClick={() => run('close', () => call('end_hire', { p_airline: airline.id, p_hire: h.id }), 'Door closed')}>Close the door</Button>
      </div>
      {door && <KeySheet door={door} onClose={() => setDoor(null)} />}
    </div>
  );
}
