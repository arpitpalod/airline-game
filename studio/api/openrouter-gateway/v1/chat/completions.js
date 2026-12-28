import { handleOpenRouterGateway } from '../../../../lib/openrouter-gateway.js';
export const config = { api: { bodyParser: false }, maxDuration: 300 };
export default function handler(req, res) {
  return handleOpenRouterGateway(req, res, 'chat/completions');
}
