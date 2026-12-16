// The Admin screen's card "The consultant exam" (migration 0083, spec 25.10; game admins). With the world paused, every
// firm writes a report on the same airlines (the most revenue first); then the game runs each airline 4 game weeks
// forward, untouched and with each firm's advice, rolled back every time. The picture: each firm's average extra
// operating profit against the untouched run, with each airline's figure as a dot, and whether the firms come out in the
// order of their models by more than the luck between airlines. Reads public.consultant_exams and consultant_exam_runs
// (admins read); the button calls the consultant edge function ({action: 'exam'}).
import { useQuery } from '@tanstack/react-query';
import { rows, startExam, supabase } from '../../lib/api';
import { useGame } from '../../lib/data';
import { inr } from '../../lib/format';
import { useAction } from '../../components/toast';
import { Badge, Button } from '../../components/ui';

type FirmResult = { firm: string; name: string; band: string; scored: number; average_inr: number | null; spread_inr: number | null;
  airlines: { airline: string; status: string; gain_inr: number | null; actions: number; refused: number }[] };
type Result = { weeks: number; firms: FirmResult[]; order: { above: string; below: string; gap_inr: number | null; luck_inr: number | null }[];
  verdict: string; error?: string };
type Exam = { id: string; status: 'writing' | 'scoring' | 'done' | 'failed'; game_day: number; weeks: number; firms: string[];
  airlines: string[]; created_at: string; note: string | null; result: Result | null };
type Run = { firm: string | null; status: string };

const VERDICT: Record<string, { tone: 'good' | 'warn' | 'bad'; text: string }> = {
  clear: { tone: 'good', text: 'Clear: the stronger models earn more' },
  'right order, not clear': { tone: 'warn', text: 'Right order, but within luck' },
  'not in the order of their models': { tone: 'bad', text: 'Not in the order of their models' },
};
const signed = (v: number) => `${v >= 0 ? '+' : '−'}${inr(Math.abs(v))}`;

export function ExamAdmin() {
  const { world } = useGame();
  const { run, busy } = useAction();
  const exam = useQuery({
    queryKey: ['admin', world.id, 'exam'],
    queryFn: async () => {
      const e = (await rows<Exam>(supabase.from('consultant_exams').select('*').eq('world_id', world.id).order('created_at', { ascending: false }).limit(1)))[0] ?? null;
      const r = e ? await rows<Run>(supabase.from('consultant_exam_runs').select('firm,status').eq('exam_id', e.id)) : [];
      return { e, r };
    },
    refetchInterval: (q) => (['writing', 'scoring'].includes((q.state.data as { e: Exam | null } | undefined)?.e?.status ?? '') ? 10_000 : false),
  });
  const e = exam.data?.e, runs = exam.data?.r ?? [];
  const going = e && (e.status === 'writing' || e.status === 'scoring');
  const paused = world.status === 'paused';
  const reports = runs.filter((x) => x.firm), written = reports.filter((x) => ['written', 'scored', 'failed'].includes(x.status)).length;
  const scored = runs.filter((x) => x.status === 'scored' || x.status === 'failed').length;
  const res = e?.result;
  const all = res?.firms.flatMap((f) => [f.average_inr ?? 0, ...f.airlines.map((a) => a.gain_inr ?? 0)]) ?? [];
  const most = Math.max(1, ...all.map(Math.abs));
  const x = (v: number) => `${50 + 48 * (v / most)}%`;
  return (
    <div className="card stack" data-admin="exam">
      <div className="card-title">
        <h2>The consultant exam</h2>
        {e && <Badge tone={e.status === 'done' ? 'good' : e.status === 'failed' ? 'bad' : 'info'}>{e.status === 'writing' ? `Writing ${written} of ${reports.length}` : e.status === 'scoring' ? `Scoring ${scored} of ${runs.length}` : e.status === 'done' ? 'Done' : 'Failed'}</Badge>}
      </div>
      {e?.status === 'failed' && <div className="small" data-exam-note>{e.note}</div>}
      {res && !res.error && (
        <div className="stack" style={{ gap: 8 }} data-exam-result>
          <div className="row" style={{ justifyContent: 'space-between', gap: 8 }}>
            <span className="small">Extra profit over {res.weeks} week{res.weeks === 1 ? '' : 's'} against no advice</span>
            <Badge tone={VERDICT[res.verdict]?.tone ?? 'warn'}>{VERDICT[res.verdict]?.text ?? res.verdict}</Badge>
          </div>
          {res.firms.map((f) => (
            <div key={f.firm} className="stack" style={{ gap: 2 }} data-exam-firm={f.firm}>
              <div className="row" style={{ justifyContent: 'space-between', gap: 8 }}>
                <span className="small"><b>{f.name}</b><span className="tiny muted"> · {f.band} models · {f.scored} airlines</span></span>
                <span className="num small">{f.average_inr == null ? 'no score' : signed(f.average_inr)}</span>
              </div>
              <div style={{ position: 'relative', height: 14, background: 'var(--line)', borderRadius: 4 }}>
                <div style={{ position: 'absolute', left: '50%', top: 0, bottom: 0, width: 1, background: 'var(--muted)' }} />
                {f.average_inr != null && <div style={{ position: 'absolute', top: 3, height: 8, borderRadius: 3,
                  left: f.average_inr >= 0 ? '50%' : x(f.average_inr), width: `${48 * Math.abs(f.average_inr) / most}%`,
                  background: f.average_inr >= 0 ? 'var(--good-ink)' : 'var(--bad-ink)' }} />}
                {f.airlines.filter((a) => a.gain_inr != null).map((a, i) => (
                  <div key={i} title={`${a.airline} ${signed(a.gain_inr!)}`} style={{ position: 'absolute', top: 4, width: 6, height: 6, borderRadius: 3,
                    left: `calc(${x(a.gain_inr!)} - 3px)`, background: 'var(--ink)' }} />
                ))}
              </div>
              <div className="tiny muted">{f.airlines.map((a) => `${a.airline} ${a.gain_inr == null ? (a.status === 'failed' ? 'no report' : 'not scored') : signed(a.gain_inr)}`).join(' · ')}</div>
            </div>
          ))}
          {res.order.map((o, i) => (
            <div key={i} className="tiny muted">{o.above} over {o.below}: {o.gap_inr == null ? 'not comparable' : `${signed(o.gap_inr)}, luck ${inr(o.luck_inr ?? 0)}`}</div>
          ))}
        </div>
      )}
      {res?.error && <div className="small">{res.error}</div>}
      {going
        ? <div className="small muted">Keep the world paused until it is done.</div>
        : paused
          ? <div><Button size="sm" busy={busy === 'exam'} onClick={() => run('exam', () => startExam(world.id), (r) => `Exam started: ${r.firms.length} firms, ${r.airlines} airlines`)}>Run the exam</Button></div>
          : <div className="small muted">{e?.status === 'done' ? 'Done: resume the world when you like. ' : ''}Pause the world to run it: every firm must read the same week.</div>}
    </div>
  );
}
