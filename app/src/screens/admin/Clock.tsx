// Admin: the game clock (0010, 0018) and the world's places (0013).
import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { call } from '../../lib/api';
import { useGame } from '../../lib/data';
import { currentWeek, num, realTime } from '../../lib/format';
import { useToast } from '../../components/toast';
import { Button, Field, Stepper } from '../../components/ui';

const WEEK_HOURS = [0.5, 1, 2, 3, 4, 6, 8, 12, 24];

export function SpeedControl() {
  const { world } = useGame();
  const toast = useToast();
  const qc = useQueryClient();
  const now = Math.round((168 / world.speed) * 100) / 100;
  const [hours, setHours] = useState(now);
  const [busy, setBusy] = useState(false);
  const label = (h: number) => (h < 1 ? `${Math.round(h * 60)} minutes` : h === 1 ? '1 hour' : `${h} hours`);
  const weeksLeft = Math.max(0, Math.floor(world.season_days / 7) - currentWeek(world) + 1);
  return (
    <div className="stack" style={{ marginTop: 8 }}>
      <div className="divider" />
      <Field label="One game week takes">
        <select className="input" value={hours} onChange={(e) => setHours(Number(e.target.value))}>
          {[...new Set([...WEEK_HOURS, now])].sort((a, b) => a - b).map((h) => <option key={h} value={h}>{label(h)}{h === now ? ' (now)' : ''}</option>)}
        </select>
      </Field>
      <p className="tiny muted">
        The {num(weeksLeft)} weeks left in the season then take about {realTime(weeksLeft * hours * 3600)}. A quarter (13 weeks) takes {realTime(13 * hours * 3600)}.
        {' '}The pre-launch is not affected: its weeks always pass in {realTime(world.prelaunch_minutes * 60)}.
      </p>
      <Button kind="secondary" disabled={hours === now} busy={busy} onClick={async () => {
        setBusy(true);
        try {
          await call('admin_set_week_hours', { p_world: world.id, p_hours: hours });
          toast(`A game week now takes ${label(hours)}`);
          await qc.invalidateQueries({ queryKey: ['world', world.id] });
        } catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(false); }
      }}>Change the clock</Button>
    </div>
  );
}

// Principle 7: places set demand (places / 50) and every scarce pool together.
export function PlacesControl() {
  const { world } = useGame();
  const toast = useToast();
  const qc = useQueryClient();
  const [places, setPlaces] = useState(world.max_airlines);
  const [busy, setBusy] = useState(false);
  const min = world.status === 'setup' ? 2 : world.max_airlines;
  return (
    <div className="stack" style={{ marginTop: 8 }}>
      <div className="divider" />
      <div className="field">
        <label>Places for players · {places}</label>
        <Stepper label="places" value={places} step={1} min={min} max={200} onChange={setPlaces} />
      </div>
      <p className="tiny muted">
        Set this to the number of colleagues expected. Travellers, aircraft in the lessor pool, delivery slots, pilots and airport capacity all
        {' '}scale with it, so the game is as tight with 10 players as with 100. When the world is full, nobody else can join.
        {world.status !== 'setup' && ' Once the world has started, places can only go up; the computer-run airlines keep their size.'}
      </p>
      <Button kind="secondary" disabled={places === world.max_airlines} busy={busy} onClick={async () => {
        setBusy(true);
        try {
          await call('admin_set_places', { p_world: world.id, p_places: places });
          toast(`The world now has ${places} places`);
          await qc.invalidateQueries({ queryKey: ['world', world.id] });
        } catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(false); }
      }}>Change places</Button>
    </div>
  );
}
