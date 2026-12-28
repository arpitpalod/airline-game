import { handleOpenRouterGateway } from '../lib/openrouter-gateway.js';

export const config = { api: { bodyParser: false }, maxDuration: 300 };

function routePath(value) {
  if (Array.isArray(value)) return value.join('/');
  return typeof value === 'string' ? value.replace(/^\/+|\/+$/g, '') : '';
}

export default function handler(req, res) {
  const path = routePath(req.query?.path);
  if (path === 'v1/models') return handleOpenRouterGateway(req, res, 'models');
  if (path === 'v1/chat/completions') return handleOpenRouterGateway(req, res, 'chat/completions');
  res.status(404).json({ error: { message: 'Unsupported gateway route.' } });
}
