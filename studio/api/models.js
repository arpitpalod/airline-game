import { guard } from '../lib/core.js';
import { listStudioModels } from '../lib/provider-registry.js';

export default async function handler(req, res) {
  if (!guard(req, res)) return;
  res.setHeader('Cache-Control', 'private, no-store, max-age=0');
  try {
    const catalogue = await listStudioModels();
    return res.status(200).json({
      list: catalogue.list,
      defaultModel: catalogue.defaultChatModel,
      defaultBuildModel: catalogue.defaultBuildModel,
      currency: 'INR'
    });
  } catch (error) {
    console.error('Provider catalogue error:', String(error?.message || error));
    return res.status(503).json({
      error: 'The Supabase provider catalogue is unavailable. Check migration 0091 and the Studio database connection.'
    });
  }
}
