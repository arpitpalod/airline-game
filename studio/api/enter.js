import { same } from '../lib/core.js';
export default function handler(req, res) {
  const k = String(req.query.k || '');
  if (!same(k, process.env.STUDIO_KEY)) return res.status(401).send('Wrong link.');
  res.setHeader('Set-Cookie', `studio=${encodeURIComponent(k)}; Path=/; Max-Age=31536000; HttpOnly; Secure; SameSite=Lax`);
  res.redirect(302, '/');
}
