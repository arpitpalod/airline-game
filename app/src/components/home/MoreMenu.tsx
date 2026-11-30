// Home's More menu: the clock, other screens, switching airline, signing out.
import { useNavigate } from 'react-router-dom';
import { supabase } from '../../lib/api';
import { useGame } from '../../lib/data';
import { WorldClock } from '../Shell';
import { Button, Icon, Sheet } from '../ui';

export function MoreMenu({ onClose }: { onClose: () => void }) {
  const { profile, myAirlines, airline, switchAirline, world, uid, ref } = useGame();
  const nav = useNavigate();
  const runs = profile?.is_admin || (world.founder_id != null && world.founder_id === uid);
  const go = (to: string) => { onClose(); nav(to); };
  return (
    <Sheet title="More" onClose={onClose}>
      <div className="stack">
        <WorldClock />
        <div className="card flush">
          <div className="list">
            <div className="item link" onClick={() => go('/market')}><Icon name="market" /><span className="grow">Get aircraft</span><Icon name="right" /></div>
            <div className="item link" onClick={() => go('/ranks')}><Icon name="trophy" /><span className="grow">Leaderboard and news</span><Icon name="right" /></div>
            <div className="item link" onClick={() => go('/studies')}><Icon name="bulb" /><span className="grow">Studies</span><Icon name="right" /></div>
            {(profile?.is_admin || Number(ref.param.consultant_open ?? 0) >= 1) &&
              <div className="item link" onClick={() => go('/consultant')}><Icon name="bulb" /><span className="grow">Consultant</span><Icon name="right" /></div>}
            <div className="item link" onClick={() => go('/worlds')}><Icon name="globe" /><span className="grow">Worlds</span><Icon name="right" /></div>
            {runs && <div className="item link" onClick={() => go('/admin')}><Icon name="shield" /><span className="grow">{profile?.is_admin ? 'Admin' : 'Your world'}</span><Icon name="right" /></div>}
          </div>
        </div>
        {myAirlines.length > 0 && (
          <div className="field">
            <label>Airline</label>
            <select className="input" value={airline.id} onChange={(e) => { onClose(); switchAirline(e.target.value); }}>
              {myAirlines.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
              <option value="new">Join with an invite code…</option>
            </select>
          </div>
        )}
        <p className="tiny muted">To use this like an app, add it to your home screen: in Safari tap Share, then Add to Home Screen.</p>
        <Button kind="secondary" block onClick={() => supabase.auth.signOut()}><Icon name="out" />Sign out</Button>
      </div>
    </Sheet>
  );
}
