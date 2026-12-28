import { handleOpenRouterGateway } from '../../../lib/openrouter-gateway.js';
export default function handler(req, res) {
  return handleOpenRouterGateway(req, res, 'models');
}
