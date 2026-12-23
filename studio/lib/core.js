import { timingSafeEqual } from 'node:crypto';
export const REPO = 'arpitpalod/airline-game';
export const same = (a = '', b = '') => !!b && a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));
export function guard(req, res) {
  const c = /(?:^|; )studio=([^;]+)/.exec(req.headers.cookie || '');
  if (c && same(decodeURIComponent(c[1]), process.env.STUDIO_KEY)) return true;
  res.status(401).json({ error: 'Open your secret link once on this phone.' });
  return false;
}
export async function gh(path, method = 'GET', body) {
  const r = await fetch(`https://api.github.com/repos/${REPO}${path}`, {
    method,
    headers: { Accept: 'application/vnd.github+json', ...(process.env.GITHUB_TOKEN && { Authorization: `Bearer ${process.env.GITHUB_TOKEN}` }) },
    body: body && JSON.stringify(body),
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`GitHub: ${d.message || r.status}`);
  return d;
}
