import { guard } from '../lib/core.js';
export default async function handler(req, res) {
  if (!guard(req, res)) return;
  const { data = [] } = await (await fetch('https://openrouter.ai/api/v1/models')).json();
  const list = data
    .filter(m => /^(z-ai|deepseek|qwen|moonshotai|amazon|minimax)\//.test(m.id) && !m.id.includes(':free')
      && !m.id.includes(':') // Exclude endpoint variants such as :batch and :tee; Studio uses synchronous chat completions.\n      && m.supported_parameters?.includes('tools') && +m.pricing.prompt > 0 && +m.pricing.prompt <= 1.5e-6)
    .sort((a, b) => b.created - a.created).slice(0, 14)
    .map(m => ({ id: m.id, name: `${m.name} · $${(m.pricing.prompt * 1e6).toFixed(2)}/$${(m.pricing.completion * 1e6).toFixed(2)}` }));
  res.json({ list });
}
