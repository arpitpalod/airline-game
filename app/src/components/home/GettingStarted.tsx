// Home's first steps for a new airline.
import { useNavigate } from 'react-router-dom';
import { Button } from '../ui';

export function GettingStarted({ hasRoute, hasRotation }: { hasRoute: boolean; hasRotation: boolean }) {
  const nav = useNavigate();
  const steps = [
    { done: hasRoute, t: 'Open your first route from your base', to: '/network' },
    { done: hasRotation, t: 'Put your aircraft on it: choose how many round trips a week', to: '/fleet' },
    { done: false, t: 'Come back after your first week of flying to see how full the flights were, then adjust how the route sells', to: '/network' },
  ];
  const next = steps.find((s) => !s.done)!;
  return (
    <div className="card accent stack">
      <div>
        <h2>Get flying</h2>
        <p className="small" style={{ marginTop: 4 }}>Three steps to your first passengers. Your wet-leased aircraft is yours from the start.</p>
      </div>
      <div className="steps">
        {steps.map((s, i) => (
          <div key={i} className={`step ${s.done ? 'done' : ''}`}>
            <div className="n">{s.done ? '✓' : i + 1}</div>
            <div className="t small" style={{ paddingTop: 3 }}>{s.t}</div>
          </div>
        ))}
      </div>
      <div><Button onClick={() => nav(next.to)}>{next === steps[0] ? 'Open a route' : next === steps[1] ? 'Go to fleet' : 'See my routes'}</Button></div>
    </div>
  );
}
