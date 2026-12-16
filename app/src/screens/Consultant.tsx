// The Claude consultant (spec 14.25): pay a fee in game money for a report on your airline from Claude. Three problems
// with evidence and up to three actions; each action runs only when you tap Do it, through the usual public function.
// Open to admins only while consultant_open is 0 (testing).
// 0080: a player asks under a firm's hire (components/Firms.tsx): the report is paid with the hire and written by the
// firm's models for the area it was hired for; without a hire only a game admin asks, for a fee, to test.
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { askConsultant, call, rows, supabase } from '../lib/api';
import { useFleet, useGame, useInvalidate, useRoutes } from '../lib/data';
import { inr, pct, weekOf } from '../lib/format';
import { useAction, useToast } from '../components/toast';
import { Badge, Button, Empty, Loading, PageHeader, Seg, Sheet } from '../components/ui';
import { useBands } from './admin/Models';
import { FirmsCard, HiredCard, type Hire } from '../components/Firms';

export interface ConsultantStatus {
  fee_inr: number; can_ask: boolean; reason: string | null; asked_today: number; per_day: number; this_quarter: number; admin: boolean; busy: boolean;
  on?: boolean; fee_share?: number; fee_min_inr?: number;   // the world's rule (0032)
  hire?: Hire | null;   // 0080: the firm hired now
}
type Tag = 'Certain' | 'Likely' | 'Guessing';
export interface ConsultantAction { title: string; fn: string; args: Record<string, string | number | boolean | number[]>; why: string; effect: string; risk: string; tag: Tag }
/** One thing a player can do, from the game's register (migration 0065): the sentence to show and how its fields map to the function. */
interface ActionField { name: string; arg: string; type: string; optional?: boolean; values?: [string | number, string][] }
interface PlayerAction { fn: string; title: string; say: string | null; fields: ActionField[] }
const usePlayerActions = () =>
  useQuery({ queryKey: ['action-list'], queryFn: () => call<PlayerAction[]>('action_list', { p_consultant: true }), staleTime: Infinity });
export interface ConsultantReport {
  id: string; game_day: number; created_at: string; alive_at?: string | null; status: 'working' | 'done' | 'failed'; fee_inr: number; model: string | null; band?: string | null;
  firm?: string | null;   // 0080: written under a firm's hire
  tokens_in: number; tokens_cached: number; tokens_out: number; cost_usd: number; error: string | null;
  report: { summary: string; problems: { title: string; evidence: string; tag: Tag }[]; actions: ConsultantAction[];
            missing: string | null; turns?: number; seconds?: number; dropped?: { title: string; fn: string; reason: string }[] } | null;
}

const TAG_TONE: Record<Tag, 'good' | 'info' | 'warn'> = { Certain: 'good', Likely: 'info', Guessing: 'warn' };
const STUCK_MS = 10 * 60_000;   // since 0083 from its last sign of life, as the server counts it (consultant_stall_minutes)
const quiet = (r: { created_at: string; alive_at?: string | null }) => Date.now() - Date.parse(r.alive_at ?? r.created_at);

function useStatus() {
  const { airline, world } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'consultant_status', world.game_day],
    queryFn: () => call<ConsultantStatus>('consultant_status', { p_airline: airline.id }),
  });
}
function useReports() {
  const { airline } = useGame();
  return useQuery({
    queryKey: ['a', airline.id, 'consultant_reports'],
    queryFn: () => rows<ConsultantReport>(supabase.from('consultant_reports').select('*').eq('airline_id', airline.id)
      .is('exam_id', null)   // 0083: the consultant exam's reports are an admin's test, not advice to the airline
      .order('created_at', { ascending: false }).limit(10)),
    refetchInterval: (q) => ((q.state.data as ConsultantReport[] | undefined)?.some((r) => r.status === 'working') ? 4000 : false),
  });
}

export function Consultant() {
  const { airline } = useGame();
  const status = useStatus();
  const reports = useReports();
  const invalidate = useInvalidate();
  const toast = useToast();
  const [confirm, setConfirm] = useState(false);
  const [asking, setAsking] = useState(false);
  const [band, setBand] = useState<string | null>(null);   // 0079: admins pick which models write it
  const s = status.data;
  const bands = useBands(!!s?.admin);
  const usable = (bands.data ?? []).filter((b) => b.models.some((m) => m.active));
  const picked = band ?? usable.find((b) => b.default)?.key ?? null;
  const list = reports.data ?? [];
  const working = list.some((r) => r.status === 'working' && quiet(r) < STUCK_MS);

  async function ask() {
    setAsking(true);
    try {
      await askConsultant(airline.id, s?.admin && picked ? picked : undefined);
      toast('Claude is reading your books. The report takes about a minute.');
      setConfirm(false);
      await invalidate();
    } catch (e) {
      toast((e as Error).message, 'error');
    } finally {
      setAsking(false);
    }
  }

  return (
    <div className="stack-lg">
      <PageHeader title="Consultant" back sub="Claude reads your airline's books and the public market, finds your three biggest money problems and suggests up to three actions. Nothing changes until you tap Do it." />
      {status.isError ? <div className="card small">The consultant could not load: {(status.error as Error).message}</div> : !s ? <Loading /> : s.hire ? (
        <div className="card stack" style={{ gap: 10 }} data-hired>
          <HiredCard h={s.hire} />
          {s.can_ask && !working
            ? <Button block onClick={() => setConfirm(true)}>Ask for a report</Button>
            : <div className="small">{working ? 'A report is being written.' : s.reason}</div>}
        </div>
      ) : (s.admin || s.can_ask) && (
        <div className="card stack" style={{ gap: 10 }}>
          <div className="row" style={{ justifyContent: 'space-between', alignItems: 'baseline' }}>
            <div><div className="tiny muted">Fee for a report</div><div className="kpi-s" style={{ fontSize: 22 }}>{inr(s.fee_inr)}</div></div>
            {s.admin && <Badge tone="accent">Admin test</Badge>}
          </div>
          <p className="small muted">{feeRule(s)} One report a game quarter, and at most {s.per_day} a day.</p>
          {s.can_ask && !working
            ? <Button block onClick={() => setConfirm(true)}>Ask Claude</Button>
            : <div className="small">{working ? 'A report is being written.' : s.reason}</div>}
        </div>
      )}
      {s && <FirmsCard />}
      {reports.isLoading ? <Loading /> : list.length === 0
        ? <Empty title="No reports yet">Your reports will show here, newest first.</Empty>
        : list.map((r, i) => <ReportCard key={r.id} r={r} open={i === 0} admin={!!s?.admin} />)}
      {confirm && s && (
        <Sheet title="Ask Claude for a report" onClose={() => setConfirm(false)}>
          <div className="stack">
            <p>{s.hire ? `${s.hire.firm_name} · one of ${s.hire.left} reports left.` : `${inr(s.fee_inr)} comes off your cash now.`} Claude looks only at your own airline and what every airline can see; it never sees the names players gave their airlines.</p>
            {s.admin && usable.length > 1 && picked && (
              <div className="stack" style={{ gap: 6 }} data-band-pick>
                <div className="small muted">Who writes it (admins, to compare)</div>
                <Seg block value={picked} onChange={setBand} options={usable.map((b) => ({ value: b.key, label: b.name }))} />
                <div className="tiny muted">
                  {usable.find((b) => b.key === picked)!.models.filter((m) => m.active).map((m) => m.name).join(', then ')}
                  {' · '}{usable.find((b) => b.key === picked)!.max_turns} turns, {usable.find((b) => b.key === picked)!.max_quotes} quotes
                </div>
              </div>
            )}
            <Button block busy={asking} onClick={ask}>{s.hire ? 'Ask' : `Pay ${inr(s.fee_inr)} and ask`}</Button>
          </div>
        </Sheet>
      )}
    </div>
  );
}

function feeRule(s: ConsultantStatus) {
  if (s.on === false) return 'This world was founded without the consultant.';
  const share = s.fee_share ?? 0.01, min = s.fee_min_inr ?? 2500000;
  if (share <= 0 && min <= 0) return 'Free in this world.';
  return `${pct(share)} of your revenue last quarter, at least ${inr(min)}, booked as a one-off cost. Refunded if the report fails.`;
}

function ReportCard({ r, open, admin }: { r: ConsultantReport; open: boolean; admin: boolean }) {
  const [show, setShow] = useState(open);
  const stuck = r.status === 'working' && quiet(r) >= STUCK_MS;
  const head = (
    <div className="row link" style={{ justifyContent: 'space-between', alignItems: 'center' }} onClick={() => setShow(!show)}>
      <div><h2 style={{ margin: 0 }}>Week {weekOf(r.game_day)}</h2><div className="tiny muted">{new Date(r.created_at).toLocaleString()}</div></div>
      {r.status === 'working' && !stuck ? <Badge tone="info">Writing…</Badge>
        : r.status === 'failed' || stuck ? <Badge tone="bad">{r.firm ? 'Not counted' : 'Fee refunded'}</Badge> : <Badge tone="good">{r.firm ? 'Hired' : inr(r.fee_inr)}</Badge>}
    </div>
  );
  if (r.status === 'working' && !stuck) return <div className="card stack">{head}<p className="small muted">Claude is reading your books. This page updates by itself.</p></div>;
  if (r.status !== 'done' || !r.report) {
    return <div className="card stack">{head}<p className="small muted">{stuck ? 'The report did not finish. Ask again to get the fee back.' : `No report this time (${r.error ?? 'unknown error'}). The fee was refunded.`}</p></div>;
  }
  const rep = r.report;
  return (
    <div className="card stack">
      {head}
      {show && (
        <>
          <p>{rep.summary}</p>
          <h3>Problems</h3>
          {rep.problems.map((p, i) => (
            <div key={i} className="stack" style={{ gap: 4 }}>
              <div className="row" style={{ justifyContent: 'space-between', gap: 8 }}><strong>{i + 1}. {p.title}</strong><Badge tone={TAG_TONE[p.tag]}>{p.tag}</Badge></div>
              <div className="small">{p.evidence}</div>
            </div>
          ))}
          <h3>What to do</h3>
          {rep.actions.length === 0 ? <p className="small muted">No action this time.</p>
            : rep.actions.map((a, i) => <ActionRow key={i} a={a} reportId={r.id} n={i} />)}
          {rep.missing && <p className="small muted">Missing: {rep.missing}</p>}
          {admin && (rep.dropped ?? []).map((d, i) => <p key={i} className="tiny muted">Left out: {d.title || 'actions'} ({d.fn || 'none'}): {d.reason}</p>)}
          {admin && <p className="tiny muted">{r.band ? `${r.band} · ` : ''}{r.model} · {rep.turns ?? '?'} turns · {rep.seconds ?? '?'} s · {r.tokens_in.toLocaleString()} in, {r.tokens_cached.toLocaleString()} cached, {r.tokens_out.toLocaleString()} out · ${Number(r.cost_usd).toFixed(3)}</p>}
        </>
      )}
    </div>
  );
}

const DONE_KEY = 'consultant-done';
const doneSet = () => { try { return new Set<string>(JSON.parse(localStorage.getItem(DONE_KEY) ?? '[]')); } catch { return new Set<string>(); } };

function ActionRow({ a, reportId, n }: { a: ConsultantAction; reportId: string; n: number }) {
  const { airline } = useGame();
  const routes = useRoutes();
  const fleet = useFleet();
  const reg = usePlayerActions().data?.find((x) => x.fn === a.fn);
  const { run, busy } = useAction();
  const key = `${reportId}:${n}`;
  const [done, setDone] = useState(() => doneSet().has(key));
  const [sure, setSure] = useState(false);
  // a field's value in plain words: a route by its airports, an aircraft by its registration, a choice by its name
  const show = (f: ActionField): string => {
    const v = a.args[f.name];
    if (v === undefined || v === null) return 'as it is';
    if (f.type === 'route') { const r = routes.data?.routes.find((x) => x.id === v); return r ? `${r.origin}–${r.dest}` : 'a route you no longer fly'; }
    if (f.type === 'aircraft') return fleet.data?.find((x) => x.id === v)?.reg ?? 'an aircraft';
    if (f.type === 'enum') return String(f.values?.find((o) => String(o[0]) === String(v))?.[1] ?? v);
    if (f.type === 'inr') return inr(Number(v));
    if (f.type === 'bool') return v ? 'on' : 'off';
    if (f.type === 'weeks') return (v as number[]).join(', ');
    return String(v);
  };
  const what = reg?.say ? reg.say.replace(/\{(\w+)\}/g, (_, k: string) => { const f = reg.fields.find((x) => x.name === k); return f ? show(f) : ''; }) : a.title;
  const params = Object.fromEntries((reg?.fields ?? []).filter((f) => a.args[f.name] !== undefined && a.args[f.name] !== null).map((f) => [f.arg, a.args[f.name]]));
  async function doIt() {
    const r = await run(key, () => call(a.fn, { p_airline: airline.id, ...params }), `Done: ${what}`);
    if (r !== undefined) {
      const s = doneSet(); s.add(key);
      try { localStorage.setItem(DONE_KEY, JSON.stringify([...s].slice(-60))); } catch { /* private mode */ }
      setDone(true); setSure(false);
    }
  }
  return (
    <div className="stack" style={{ gap: 4, borderTop: '1px solid var(--line)', paddingTop: 8 }}>
      <div className="row" style={{ justifyContent: 'space-between', gap: 8 }}><strong>{a.title}</strong><Badge tone={TAG_TONE[a.tag]}>{a.tag}</Badge></div>
      <div className="small">{a.why}</div>
      <div className="small"><span className="muted">Should change:</span> {a.effect}</div>
      <div className="small"><span className="muted">Could go wrong:</span> {a.risk}</div>
      {done ? <div className="small good">Done</div>
        : reg && <div><Button size="sm" kind="secondary" onClick={() => setSure(true)}>Do it</Button></div>}
      {sure && (
        <Sheet title="Do this?" onClose={() => setSure(false)}>
          <div className="stack">
            <p><strong>{what}</strong></p>
            <p className="small muted">It runs exactly as if you made the change on its own screen, and you can change it back there.</p>
            <Button block busy={busy === key} onClick={doIt}>Do it</Button>
          </div>
        </Sheet>
      )}
    </div>
  );
}
