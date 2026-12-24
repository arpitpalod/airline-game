import { guard } from '../lib/core.js';

// Curated for synchronous chat + multi-step MCP tool use. Keep the list small
// and limited to known providers/models; runtime catalogue checks below ensure
// only currently available, priced, tool-capable chat models are shown.
const CURATED_MODELS = [
  { id: 'anthropic/claude-sonnet-5.6', label: 'Claude Sonnet 5.6 · Best overall' },
  { id: 'openai/gpt-6.2-sol', label: 'GPT-6.2 Sol · Strong reasoning' },
  { id: 'z-ai/glm-5.4', label: 'GLM-5.4 · Value' },
  { id: 'anthropic/claude-haiku-5.5', label: 'Claude Haiku 5.5 · Budget' },
  { id: 'openai/gpt-6-luna', label: 'GPT-6 Luna · Budget' },
  { id: 'mistralai/mistral-5-flash', label: 'Mistral 5 Flash · Budget' }
];

export default async function handler(req, res) {
  if (!guard(req, res)) return;
  try {
    const response = await fetch('https://openrouter.ai/api/v1/models?supported_parameters=tools');
    if (!response.ok) throw new Error(`OpenRouter model catalogue returned ${response.status}`);
    const { data = [] } = await response.json();
    const available = new Map(data.map(model => [model.id, model]));
    const list = CURATED_MODELS.flatMap(entry => {
      const model = available.get(entry.id);
      if (!model || !model.supported_parameters?.includes('tools')) return [];
      const input = Number(model.pricing?.prompt);
      const output = Number(model.pricing?.completion);
      if (!Number.isFinite(input) || !Number.isFinite(output) || input <= 0 || output <= 0) return [];
      return [{
        id: model.id,
        name: `${entry.label} · $${(input * 1e6).toFixed(2)}/$${(output * 1e6).toFixed(2)} per 1M`
      }];
    });
    res.json({ list, defaultModel: list.some(m => m.id === 'anthropic/claude-sonnet-5.6') ? 'anthropic/claude-sonnet-5.6' : list[0]?.id || null });
  } catch (error) {
    console.error('Model catalogue error:', error);
    res.status(502).json({ error: 'Could not load the curated OpenRouter models. Please retry shortly.' });
  }
}
