import { handleOpenRouterGateway } from '../../../lib/openrouter-gateway.js';

export const config = { api: { bodyParser: false }, maxDuration: 300 };

export default function handler(req, res) {
  const path = Array.isArray(req.query?.path) ? req.query.path.join('/') : '';
  if (path === 'v1/models') return handleOpenRouterGateway(req, res, 'models');
  if (path === 'v1/chat/completions') return handleOpenRouterGateway(req, res, 'chat/completions');
  res.status(404).json({ error: { message: 'Unsupported gateway route.' } });
}
