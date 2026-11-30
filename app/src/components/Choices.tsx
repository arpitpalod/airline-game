// One way to show a one-setting choice (refactor, part 4): a list of options as radio buttons, the one in force marked
// "now", and an Expect card with what the choice would cost or bring. Used by Ops' strategies, a route's How it sells,
// and founding a world.
import type { ReactNode } from 'react';

export interface Choice { key: string; name: string; blurb?: ReactNode; good_for?: string | null; disabled?: boolean; tag?: string }

export function Choices({ items, now, pick, onPick, label, className = 'choices' }: {
  items: Choice[]; now?: string; pick?: string; onPick: (k: string) => void; label: string; className?: string;
}) {
  return (
    <div className={className} role="radiogroup" aria-label={label}>
      {items.map((s) => (
        <button key={s.key} type="button" role="radio" aria-label={s.name} aria-checked={pick === s.key} disabled={s.disabled}
          className={`choice${pick === s.key ? ' on' : ''}`} style={s.disabled ? { opacity: 0.5, cursor: 'default' } : undefined}
          onClick={() => !s.disabled && onPick(s.key)}>
          <div className="t">{s.name}{(s.tag ?? (now === s.key ? 'now' : null)) && <span className="tiny muted" style={{ fontWeight: 400 }}> · {s.tag ?? 'now'}</span>}</div>
          {s.blurb && <div className="d">{s.blurb}</div>}
          {s.good_for && <div className="d" style={{ color: 'var(--faint)' }}>{s.good_for}</div>}
        </button>
      ))}
    </div>
  );
}

export function Expect({ title, items, note }: { title: ReactNode; items: { label: string; v: ReactNode; note?: ReactNode; tone?: 'good' | 'bad' }[]; note?: ReactNode }) {
  return (
    <div className="card stack" style={{ gap: 10 }}>
      <div className="small muted">{title}</div>
      <div className="grid2">
        {items.map((e) => (
          <div key={e.label}><div className="tiny muted">{e.label}</div><div className="kpi-s">{e.v}</div>
            {e.note && <div className={`tiny ${e.tone === 'good' ? 'good' : e.tone === 'bad' ? 'bad-ink' : 'muted'}`}>{e.note}</div>}</div>
        ))}
      </div>
      {note && <div className="tiny muted" style={{ borderTop: '1px solid var(--line)', paddingTop: 8 }}>{note}</div>}
    </div>
  );
}
