// Home's quick wins for a new airline (migration 0058, spec 14.46): it starts on a price list, and three choices across
// its network follow in order of size. One card at a time, each with what the airline's own last flights say it is
// worth; nothing to read up on first (principle 9: a headline and a line).
import { useQuickWins } from '../../lib/data';
import { useGame } from '../../lib/data';
import { call } from '../../lib/api';
import { inr, num } from '../../lib/format';
import { useAction } from '../toast';
import { Button } from '../ui';

export function QuickWins() {
  const { airline } = useGame();
  const w = useQuickWins();
  const { run, busy } = useAction();
  const d = w.data;
  if (!d || d.routes === 0) return null;
  const flown = d.weeks > 0;
  const weeks = `${num(d.weeks)} ${d.weeks === 1 ? 'week' : 'weeks'}`;
  const step =
    d.pricing === 'list' ? {
      title: 'Let autopilot move fares',
      line: flown ? `Your last ${weeks} of flights took ${inr(d.took)} · up to ${inr(Math.max(0, d.could - d.took))} more was there` : 'Every route sells at one fare until you do',
      label: 'Switch it on', done: 'Autopilot moves your fares from the next week of selling',
      go: () => call('set_pricing', { p_airline: airline.id, p_pricing: 'autopilot' }),
    } : d.saver_days === 0 ? {
      title: 'Close Saver a week before departure',
      line: flown ? `${num(d.business_on_saver)} business travellers bought Saver in their last fortnight · ${inr(d.below_flexi)} below Flexi` : 'Saver is on sale to the last day until you do',
      label: 'Close it', done: 'Saver closes 7 days before departure from the next week of selling',
      go: () => call('set_rm_network', { p_airline: airline.id, p_policy: null, p_overbook: null, p_saver_days: 7 }),
    } : d.overbook === 'off' ? {
      title: 'Sell a few more seats than you have',
      line: flown ? `${num(d.no_show_seats)} seats flew empty on full flights: travellers who did not show` : 'One booking a seat until you do',
      label: 'Overbook', done: 'Overbooking is on from the next week of selling',
      go: () => call('set_rm_network', { p_airline: airline.id, p_policy: null, p_overbook: 'standard', p_saver_days: null }),
    } : null;
  if (!step) return null;
  return (
    <div className="card accent stack" data-quick-win>
      <div>
        <h2>{step.title}</h2>
        <p className="small" style={{ marginTop: 4 }}>{step.line}</p>
      </div>
      <div><Button busy={busy === 'qw'} onClick={() => run('qw', step.go, step.done)}>{step.label}</Button></div>
    </div>
  );
}
