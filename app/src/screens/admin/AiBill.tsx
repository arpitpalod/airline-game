// The Admin screen's card "The AI bill" (migration 0078, spec 25.6): real money spent on Claude by the in-game
// consultant this month against the budget, what one read of each look-up costs, the last week's reports split into
// the playbook, each look-up and the consultant's writing, and the door's look-ups (public.admin_ai_bill; game admins
// only, read only). The rule: the API counts tokens per turn; a turn's new tokens, less the consultant's own writing
// sent back, are shared among the look-ups of the turn before by characters; the door's are characters times the
// tokens a character the reports measured. Real rupees, not game rupees: ai_inr_per_usd to the dollar.
// 0079: each report at its own model's prices (Anthropic's cache, or OpenRouter's full price on every turn), and the
// month split by provider.
import { useQuery } from '@tanstack/react-query';
import { call } from '../../lib/api';
import { num } from '../../lib/format';
import { Badge } from '../../components/ui';

type Line = { what: string; turn: number; chars?: number; tokens: number; usd: number; turns?: number };
type Report = { at: string; airline: string; model: string; band?: string | null; provider?: string; status: string; turns: number; usd: number; inr: number;
                tokens: { fresh: number; cached: number; written: number }; lines: Line[] };
type Door = { day: string; airline: string; calls: number; refused: number; chars: number; tokens_about: number; inr_if_read_once: number };
type Avg = { name: string; reads: number; chars: number; tokens: number; inr_a_read: number };
type Bill = { days: number; tokens_a_char: number; ratio_measured: boolean; by_lookup: Avg[]; reports: Report[]; door: Door[];
              month: { spent_usd: number; spent_inr: number; budget_usd: number; spent_pct: number; reports: number;
                       by_provider?: Record<string, number> } };   // 0079: Anthropic and OpenRouter apart

const rs = (x: number) => `₹${x < 10 ? x.toFixed(2) : num(x)}`;   // real rupees, small amounts with paise
const day = (s: string) => new Date(s).toLocaleDateString('en-IN', { day: 'numeric', month: 'short' });
const short = (m: string) => m.replace(/^[a-z]+:/, '').replace(/^claude-/, '').replace(/:free$/, ' (free)');   // 'anthropic:claude-sonnet-5-5' → 'sonnet-5-5'
const PROVIDER: Record<string, string> = { anthropic: 'Anthropic', openrouter: 'OpenRouter' };

export function AiBillAdmin() {
  const b = useQuery({ queryKey: ['admin', 'ai_bill'], queryFn: () => call<Bill>('admin_ai_bill', { p_days: 7 }), staleTime: 60_000 });
  if (!b.data) return null;
  const d = b.data, m = d.month;
  const share = m.spent_pct ?? 0;
  return (
    <div className="card stack" data-admin="ai-bill">
      <div className="card-title">
        <h2>The AI bill</h2>
        <Badge tone={share >= 80 ? 'bad' : share >= 50 ? 'warn' : 'good'}>{rs(m.spent_inr)} this month</Badge>
      </div>
      <div className="small muted" data-bill="month">
        ${m.spent_usd.toFixed(2)} of ${num(m.budget_usd)} ({num(share, 1)}%) · {num(m.reports)} {m.reports === 1 ? 'report' : 'reports'}
      </div>
      <div className="small row" style={{ gap: 12 }} data-bill="providers">
        {['anthropic', 'openrouter'].map((p) => (
          <span key={p} data-bill-provider={p}>{PROVIDER[p]} <b className="num">${(m.by_provider?.[p] ?? 0).toFixed(4)}</b> <span className="tiny muted">{rs((m.by_provider?.[p] ?? 0) * (m.spent_usd ? m.spent_inr / m.spent_usd : 90))}</span></span>
        ))}
      </div>
      {!!d.by_lookup.length && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="small muted">One read of each look-up, last {d.days} days</div>
          {d.by_lookup.map((a) => (
            <div key={a.name} className="small row" style={{ justifyContent: 'space-between' }} data-bill-lookup={a.name}>
              <span><b>{a.name}</b> <span className="tiny muted">×{num(a.reads)}</span></span>
              <span className="num">{num(a.tokens)} tokens · {rs(a.inr_a_read)}</span>
            </div>
          ))}
        </div>
      )}
      {!!d.reports.length && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="small muted">Reports, last {d.days} days</div>
          {d.reports.map((r) => (
            <details key={r.at} className="small" data-bill-report={r.airline}>
              <summary>
                {day(r.at)} · {r.airline} · {r.band ? `${r.band}: ` : ''}{short(r.model)} · <b>{rs(r.inr)}</b>
                <span className="tiny muted"> · {r.turns} turns · {num(r.tokens.fresh + r.tokens.cached + r.tokens.written)} tokens</span>
              </summary>
              <div className="stack" style={{ gap: 2, marginTop: 4 }}>
                {r.lines.map((l, i) => (
                  <div key={i} className="tiny row" style={{ justifyContent: 'space-between' }}>
                    <span>{l.what}{l.what === 'playbook and tools' ? (l.turns ? ` · sent ${l.turns} times` : '') : ` · turn ${l.turn}`}</span>
                    <span className="num">{num(l.tokens)} tokens · ${l.usd.toFixed(4)}</span>
                  </div>
                ))}
              </div>
            </details>
          ))}
        </div>
      )}
      {!!d.door.length && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="small muted">The door, last {d.days} days (the consultant's own AI pays)</div>
          {d.door.map((x) => (
            <div key={`${x.day}${x.airline}`} className="small row" style={{ justifyContent: 'space-between' }} data-bill-door={x.airline}>
              <span>{day(x.day)} · {x.airline} · {num(x.calls)} look-ups{x.refused ? `, ${num(x.refused)} refused` : ''}</span>
              <span className="num">about {num(x.tokens_about)} tokens · {rs(x.inr_if_read_once)}</span>
            </div>
          ))}
        </div>
      )}
      <div className="tiny muted">
        Tokens a character: {num(d.tokens_a_char, 3)}{d.ratio_measured ? ', measured from the reports' : ', a first guess until a report measures it'}.
      </div>
    </div>
  );
}
