import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { HashRouter } from 'react-router-dom';
import '@fontsource/inter/400.css';
import '@fontsource/inter/500.css';
import '@fontsource/inter/600.css';
import '@fontsource/space-grotesk/500.css';
import '@fontsource/space-grotesk/600.css';
import '@fontsource/space-grotesk/700.css';
import './styles.css';
import { App } from './App';
import { ToastProvider } from './components/toast';
import { UpdateBanner } from './components/UpdateBanner';
import { logEvent } from './lib/api';

// Script errors outside a screen are reported to the server's log too (migration 0051). The browser's harmless
// ResizeObserver notice is not an error.
window.addEventListener('error', (e) => {
  if (/ResizeObserver loop/.test(e.message)) return;
  logEvent('crash', null, null, e.message || 'Script error', { stack: e.error?.stack?.slice(0, 3000), at: `${e.filename}:${e.lineno}:${e.colno}` });
});
window.addEventListener('unhandledrejection', (e) => {
  const r = e.reason as { message?: string; stack?: string } | undefined;
  logEvent('crash', null, null, String(r?.message ?? e.reason).slice(0, 1000), { stack: r?.stack?.slice(0, 3000), unhandled: true });
});

const qc = new QueryClient({
  defaultOptions: { queries: { staleTime: 30_000, retry: 1, refetchOnWindowFocus: true } },
});

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <QueryClientProvider client={qc}>
      <HashRouter>
        <ToastProvider>
          <UpdateBanner />
          <App />
        </ToastProvider>
      </HashRouter>
    </QueryClientProvider>
  </StrictMode>,
);
