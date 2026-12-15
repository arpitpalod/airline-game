// The Admin screen's card of what a consultant can ask (migration 0074, spec 14.62; stage 1 of spec section 25): the
// rows of consultant_lookups (the answers, the quotes, what is served only through the door, and since 0081 what never is) and the ready
// questions of consultant_prompts. Read only: the list changes with a migration.
import { useQuery } from '@tanstack/react-query';
import { rows, supabase } from '../../lib/api';

interface Lookup { name: string; kind: string; does: string; slow: boolean; outside_only: boolean; inside_only: boolean; sort: number }
interface Prompt { key: string; title: string; reads: string[]; sort: number }
const KINDS: [string, string][] = [['data', 'Answers'], ['quote', 'Quotes'], ['context', 'Context'], ['prompts', 'Ready questions']];
const first = (s: string) => s.replace(/\{\w+:\w+\}/g, 'a few').split(/(?<=[.:]) /)[0].replace(/[.:]$/, '');

export function LookupsAdmin() {
  const list = useQuery({ queryKey: ['consultant_lookups'],
    queryFn: () => rows<Lookup>(supabase.from('consultant_lookups').select('name,kind,does,slow,outside_only,inside_only,sort').eq('active', true).order('sort')) });
  const prompts = useQuery({ queryKey: ['consultant_prompts'],
    queryFn: () => rows<Prompt>(supabase.from('consultant_prompts').select('key,title,reads,sort').eq('active', true).order('sort')) });
  if (!list.data?.length) return null;
  return (
    <div className="card stack" data-admin="lookups">
      <div className="card-title"><h2>What a consultant can ask</h2><span className="small muted">{list.data.length} look-ups</span></div>
      {KINDS.map(([k, label]) => {
        const of = list.data!.filter((l) => l.kind === k);
        if (!of.length) return null;
        return (
          <div key={k} className="stack" style={{ gap: 4 }}>
            <div className="small muted">{label}</div>
            {of.map((l) => (
              <div key={l.name} className="small" data-lookup={l.name}>
                <b>{l.name}</b>{l.slow ? ' · up to 30 seconds' : ''}{l.outside_only ? ' · through the door only' : ''}{l.inside_only ? ' · a firm\'s own, never at the door' : ''}
                <div className="tiny muted">{first(l.does)}</div>
              </div>
            ))}
          </div>
        );
      })}
      {!!prompts.data?.length && (
        <div className="stack" style={{ gap: 4 }}>
          <div className="small muted">The ready questions</div>
          {prompts.data.map((p) => (
            <div key={p.key} className="small" data-prompt={p.key}><b>{p.title}</b><div className="tiny muted">reads {p.reads.join(', ')}</div></div>
          ))}
        </div>
      )}
    </div>
  );
}
