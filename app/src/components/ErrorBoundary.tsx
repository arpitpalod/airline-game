import { Component, type ErrorInfo, type ReactNode } from 'react';
import { logEvent } from '../lib/api';

// A screen that throws shows a way out instead of a blank page.
export class ErrorBoundary extends Component<{ children: ReactNode }, { error: Error | null }> {
  state = { error: null as Error | null };
  static getDerivedStateFromError(error: Error) { return { error }; }
  componentDidCatch(error: Error, info: ErrorInfo) {   // reported to the server's log (migration 0051)
    logEvent('crash', null, null, error.message, { stack: error.stack?.slice(0, 3000), component: info.componentStack?.slice(0, 2000) });
  }
  render() {
    if (!this.state.error) return this.props.children;
    return (
      <div className="card bad stack" style={{ margin: 16 }}>
        <h2>Something went wrong on this screen</h2>
        <p className="small">{this.state.error.message}</p>
        <div className="row">
          <button className="btn" onClick={() => { this.setState({ error: null }); location.hash = '#/'; }}>Go home</button>
          <button className="btn secondary" onClick={() => location.reload()}>Reload</button>
        </div>
      </div>
    );
  }
}
