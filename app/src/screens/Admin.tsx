// Admin: invite link, start, pause and resume. For profiles marked is_admin, and for the founder of a world founded by a
// player (0027: invite, pause, pace, turns and places; not the start, disruptions or the game-wide cards). The server
// checks this again.
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { call } from '../lib/api';
import { useGame, useWorldAirlines } from '../lib/data';
import { clock, inPrelaunch } from '../lib/game';
import { currentWeek, num, realTime, weekHours, weekLabel } from '../lib/format';
import { useToast } from '../components/toast';
import { Badge, Button, Empty, Kpi, PageHeader, Sheet } from '../components/ui';
import { TurnControl } from './Worlds';
import { PlacesControl, SpeedControl } from './admin/Clock';
import { DisruptionsAdmin } from './admin/Disruptions';
import { StorageAdmin } from './admin/Storage';
import { BooksAdmin } from './admin/Books';
import { AutopilotAdmin } from './admin/Autopilot';
import { ConnectionsAdmin } from './admin/Connections';
import { LookupsAdmin } from './admin/Lookups';
import { DoorAdmin } from './admin/Door';
import { AiBillAdmin } from './admin/AiBill';
import { ModelsAdmin } from './admin/Models';
import { FirmsAdmin } from './admin/Firms';
import { ExamAdmin } from './admin/Exam';
import { BotsAdmin, StrategiesAdmin } from './admin/Bots';

export function Admin() {
  const { profile, world, uid } = useGame();
  const airlines = useWorldAirlines();
  const admin = !!profile?.is_admin;
  const founder = world.founder_id != null && world.founder_id === uid;
  const toast = useToast();
  const qc = useQueryClient();
  const nav = useNavigate();
  const [confirm, setConfirm] = useState<'start' | 'pause' | 'resume' | null>(null);
  const [busy, setBusy] = useState(false);
  const invite = useQuery({ queryKey: ['admin', world.id, 'invite'], enabled: admin || founder, queryFn: () => call<string>('admin_world_invite', { p_world: world.id }) });

  if (!admin && !founder) return <Empty title="Admins only" />;
  const players = (airlines.data ?? []).filter((a) => !a.is_ai);
  const link = invite.data ? `${location.origin}${location.pathname}#/join?code=${invite.data}` : '';
  const c = clock(world);

  async function act(fn: string, ok: string) {
    setBusy(true);
    try {
      await call(fn, { p_world: world.id });
      toast(ok);
      await qc.invalidateQueries({ queryKey: ['world', world.id] });
      setConfirm(null);
    } catch (e) { toast((e as Error).message, 'error'); } finally { setBusy(false); }
  }

  return (
    <div className="stack-lg">
      <PageHeader title={admin ? 'Admin' : 'Your world'} sub={founder ? `${world.name} · you founded it` : world.name} />
      <div className="grid4-d">
        <Kpi label="Status" value={world.status} note={world.status === 'running' && inPrelaunch(world) ? 'pre-launch' : `a week in ${weekHours(world.speed)}`} />
        <Kpi label="Game week" value={currentWeek(world)} note={weekLabel(currentWeek(world), world.start_date).split(' · ')[1]} />
        <Kpi label="Players" value={`${players.length} / ${world.max_airlines}`} />
        <Kpi label="Demand scale" value={num(world.demand_scale, 2)} note="about players / 50" />
      </div>
      <div className="split-even">
        <div className="card stack">
          <h2>Invite colleagues</h2>
          <p className="small muted">Anyone with this link can create an account and found an airline in {world.name}.</p>
          {invite.error ? <div className="card bad small">{(invite.error as Error).message}</div> : (
            <div className="card tight num small" style={{ wordBreak: 'break-all' }}>{link || 'Loading…'}</div>
          )}
          <div className="row">
            <Button disabled={!link} onClick={async () => { await navigator.clipboard.writeText(link); toast('Invite link copied'); }}>Copy link</Button>
            {'share' in navigator && <Button kind="secondary" disabled={!link} onClick={() => navigator.share({ title: 'Join my airline game', text: `Run an airline against us. Invite code ${invite.data}.`, url: link }).catch(() => {})}>Share</Button>}
          </div>
          {invite.data && <p className="tiny muted">Invite code: <span className="num strong">{invite.data}</span></p>}
        </div>
        <div className="card stack">
          <h2>Clock</h2>
          {world.status === 'setup' && world.min_players != null && (
            <p className="small muted">It starts by itself once {world.min_players} players have joined ({players.length} so far){world.join_deadline ? `, or closes on ${new Date(world.join_deadline).toLocaleDateString()} if not` : ''}.</p>
          )}
          {world.status === 'setup' && admin && <>
            <p className="small muted">Starting fills the lessor pool, starts the clock and plays the first week at once, so the computer-run airlines and seats on sale appear straight away. First comes the pre-launch: {world.prelaunch_weeks} weeks in {realTime(world.prelaunch_minutes * 60)}, with nothing flying. First flights are in week {world.prelaunch_weeks + 1}; after that a game week takes {weekHours(world.speed)}. Check the places first: they can only go up after the start.</p>
            <Button onClick={() => setConfirm('start')}>Start the world</Button>
          </>}
          {world.status === 'running' && <>
            <p className="small muted">Running{inPrelaunch(world) ? ', in the pre-launch' : ''}. This week's results in about {c.nextInSec != null ? realTime(c.nextInSec) : '–'}.</p>
            <Button kind="secondary" onClick={() => setConfirm('pause')}>Pause</Button>
          </>}
          {world.status === 'paused' && <Button onClick={() => setConfirm('resume')}>Resume</Button>}
          {world.status === 'ended' && <Badge>Season over</Badge>}
          {world.status !== 'ended' && <SpeedControl />}
          {world.status !== 'ended' && <TurnControl world={world} onDone={() => qc.invalidateQueries({ queryKey: ['world', world.id] })} />}
          {world.status !== 'ended' && <PlacesControl />}
        </div>
      </div>
      {admin && (
        <div className="card row" style={{ justifyContent: 'space-between' }}>
          <div><h2>Data bank</h2><p className="small muted">Every route's truth, week by week. Read only.</p></div>
          <Button kind="secondary" onClick={() => nav('/admin/databank')}>Open</Button>
        </div>
      )}
      {admin && <AutopilotAdmin />}
      {admin && <ConnectionsAdmin />}
      {admin && <LookupsAdmin />}
      {admin && <DoorAdmin />}
      {admin && <AiBillAdmin />}
      {admin && <ModelsAdmin />}
      {admin && <FirmsAdmin />}
      {admin && <ExamAdmin />}
      {admin && <StorageAdmin />}
      {admin && <BooksAdmin />}
      {admin && <DisruptionsAdmin />}
      {admin && <StrategiesAdmin />}
      {admin && <BotsAdmin />}
      {confirm && (
        <Sheet title={confirm === 'start' ? 'Start the world?' : confirm === 'pause' ? 'Pause the world?' : 'Resume the world?'} onClose={() => setConfirm(null)}>
          <div className="stack">
            <p className="small">{confirm === 'start' ? `${players.length} players have joined. Players can still join after the start.` : confirm === 'pause' ? 'No game weeks are processed while paused, and players cannot act.' : 'Game weeks start again from where they stopped.'}</p>
            <Button block busy={busy} onClick={() => act(confirm === 'start' ? 'admin_start_world' : confirm === 'pause' ? 'admin_pause_world' : 'admin_resume_world',
              confirm === 'start' ? 'The world has started' : confirm === 'pause' ? 'Paused' : 'Resumed')}>
              {confirm === 'start' ? 'Start' : confirm === 'pause' ? 'Pause' : 'Resume'}
            </Button>
          </div>
        </Sheet>
      )}
    </div>
  );
}
