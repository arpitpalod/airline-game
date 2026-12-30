import pg from 'pg';

const { Pool } = pg;
let pool;
const round = value => Number(Number(value).toFixed(8));
const finite = value => Number.isFinite(Number(value)) && Number(value) >= 0;

function dbPool() {
  const url = process.env.STUDIO_WRITER_URL;
  if (!url) throw new Error('Provider catalogue is unavailable: STUDIO_WRITER_URL is not configured.');
  if (!pool) {
    pool = new Pool({
      connectionString: url, ssl: { rejectUnauthorized: false }, max: 2,
      idleTimeoutMillis: 10_000, connectionTimeoutMillis: 8_000,
      statement_timeout: 8_000, query_timeout: 10_000,
      application_name: 'airline-studio-provider-registry'
    });
    pool.on('error', () => {});
  }
  return pool;
}

async function withReader(run) {
  const client = await dbPool().connect();
  let open = false;
  try {
    await client.query('BEGIN');
    open = true;
    await client.query('SET LOCAL ROLE studio_history_access');
    const value = await run(client);
    await client.query('COMMIT');
    open = false;
    return value;
  } catch (error) {
    if (open) try { await client.query('ROLLBACK'); } catch {}
    throw error;
  } finally {
    client.release();
  }
}

function parseModelRef(value) {
  const match = /^(openrouter|sarvam|indierouter)::([a-z0-9][a-z0-9._-]{0,99})$/i.exec(String(value || ''));
  if (!match) throw new Error('Choose a valid provider and model from the Studio catalogue.');
  return { provider: match[1].toLowerCase(), model_key: match[2] };
}

export function calculateModelCostInr(model, usage = {}, fxRate = 93.5725) {
  const rate = Number(fxRate);
  if (!Number.isFinite(rate) || rate <= 0) throw new Error('The fixed USD-to-INR conversion rate is unavailable.');
  const promptTokens = Math.max(0, Number(usage.prompt_tokens ?? usage.input_tokens) || 0);
  const completionTokens = Math.max(0, Number(usage.completion_tokens ?? usage.output_tokens) || 0);
  const cachedTokens = Math.min(promptTokens, Math.max(0, Number(
    usage.prompt_tokens_details?.cached_tokens
      ?? usage.input_tokens_details?.cached_tokens
      ?? usage.cache_read_input_tokens
      ?? 0
  ) || 0));

  let base;
  if (model.provider === 'openrouter' && usage.cost !== null && usage.cost !== undefined && finite(usage.cost)) {
    base = Number(usage.cost) * rate;
  } else {
    if (!finite(model.input_inr_per_million) || !finite(model.cached_input_inr_per_million)
      || !finite(model.output_inr_per_million)) {
      throw new Error('Verified INR token pricing is unavailable for this model.');
    }
    const uncached = Math.max(0, promptTokens - cachedTokens);
    base = (
      uncached * Number(model.input_inr_per_million)
      + cachedTokens * Number(model.cached_input_inr_per_million)
      + completionTokens * Number(model.output_inr_per_million)
    ) / 1_000_000;
  }

  const gstRate = model.rate_includes_gst ? 0 : Math.max(0, Number(model.gst_rate) || 0);
  const tax = base * gstRate;
  return {
    prompt_tokens: promptTokens,
    completion_tokens: completionTokens,
    cost_inr: round(base),
    tax_inr: round(tax),
    total_inr: round(base + tax)
  };
}

export async function listStudioModels() {
  return withReader(async client => {
    const [models, settings] = await Promise.all([
      client.query(`
        SELECT p.provider, p.api_base_url, p.default_chat_model, p.default_build_model,
          m.model_key, m.provider_model_id, m.display_name, m.context_tokens,
          m.input_inr_per_million, m.cached_input_inr_per_million, m.output_inr_per_million,
          p.gst_rate AS gst_rate, m.rate_includes_gst, m.supports_tools, m.supports_streaming,
          m.pricing_stale, m.enabled AS model_enabled,
          studio_private.read_studio_provider_secret(p.api_key_secret_name) IS NOT NULL AS credential_ready
        FROM studio_private.studio_provider_settings p
        JOIN studio_private.studio_model_catalogue m ON m.provider=p.provider
        WHERE p.enabled=true AND m.enabled=true
        ORDER BY p.provider, m.display_name
      `),
      client.query(`
        SELECT setting_key, setting_value #>> '{}' AS setting_value
        FROM studio_private.studio_cost_settings
        WHERE setting_key IN ('default_chat_model_ref','default_build_model_ref')
      `)
    ]);
    const config = Object.fromEntries(settings.rows.map(row => [row.setting_key, row.setting_value]));
    const list = models.rows.filter(row => row.credential_ready).map(row => {
      const input = Number(row.input_inr_per_million);
      const output = Number(row.output_inr_per_million);
      const taxLabel = Number(row.gst_rate) > 0 && !row.rate_includes_gst ? ' + GST' : '';
      return {
        id: row.provider + '::' + row.model_key,
        name: row.provider[0].toUpperCase() + row.provider.slice(1) + ' · ' + row.display_name + ' · ₹' + input + '/₹' + output + ' per 1M' + taxLabel
          + (row.pricing_stale ? ' · last-known rate' : ''),
        provider: row.provider,
        context_tokens: row.context_tokens,
        supports_tools: row.supports_tools,
        pricing_stale: row.pricing_stale
      };
    });
    const available = new Set(list.map(item => item.id));
    const defaultChatModel = available.has(config.default_chat_model_ref)
      ? config.default_chat_model_ref : list[0]?.id || null;
    const defaultBuildModel = available.has(config.default_build_model_ref) ? config.default_build_model_ref : defaultChatModel;
    if (list.length) list.unshift({ id: 'auto', name: 'Auto · balanced (cost, capability, reliability)', provider: 'auto', supports_tools: true });
    return { list, defaultChatModel, defaultBuildModel };
  });
}

export async function selectStudioModel({ mode = 'chat', maxBudgetInr = null, exclude = [] } = {}) {
  const candidates = await withReader(async client => {
    const result = await client.query(`
      SELECT p.provider, p.api_base_url, p.api_key_secret_name, p.gst_rate AS gst_rate,
        m.model_key, m.provider_model_id, m.display_name, m.context_tokens,
        m.input_inr_per_million, m.cached_input_inr_per_million, m.output_inr_per_million,
        m.rate_includes_gst, m.supports_tools, m.pricing_stale, m.metadata,
        COALESCE(health.total,0)::int AS health_total, COALESCE(health.successes,0)::int AS health_successes,
        studio_private.read_studio_provider_secret(p.api_key_secret_name) AS api_key
      FROM studio_private.studio_provider_settings p
      JOIN studio_private.studio_model_catalogue m ON m.provider=p.provider
      LEFT JOIN LATERAL (
        SELECT count(*) AS total, count(*) FILTER (WHERE succeeded) AS successes
        FROM studio_private.studio_model_health h
        WHERE h.provider=m.provider AND h.model_key=m.model_key
          AND h.created_at > now() - interval '30 days'
      ) health ON true
      WHERE p.enabled=true AND m.enabled=true AND m.supports_tools=true
      ORDER BY p.provider, m.model_key
    `);
    return result.rows.filter(row => row.api_key);
  });
  if (!candidates.length) throw new Error('Auto selection has no configured provider models. Add at least one provider API key to Supabase Vault.');
  const inputTokens = mode === 'build' ? 20_000 : 8_000;
  const outputTokens = mode === 'build' ? 16_384 : 4_096;
  const scored = candidates.map(row => {
    const multiplier = row.rate_includes_gst ? 1 : 1 + Number(row.gst_rate || 0);
    const estimated = multiplier * (
      inputTokens * Number(row.input_inr_per_million)
      + outputTokens * Number(row.output_inr_per_million)
    ) / 1_000_000;
    const metadata = row.metadata && typeof row.metadata === 'object' ? row.metadata : {};
    const capabilityDefault = row.context_tokens ? Math.min(1, Number(row.context_tokens) / 1_048_576) : 0.5;
    const capability = Math.max(0, Math.min(1, Number(metadata.capability_score ?? capabilityDefault)));
    const observedReliability = (Number(row.health_successes) + 2.5) / (Number(row.health_total) + 5);
    const reliability = Math.max(0, Math.min(1, Number(row.health_total) ? observedReliability : (metadata.reliability_score ?? 0.5)));
    return { row, estimated, capability, reliability };
  }).filter(item => Number.isFinite(item.estimated)
    && !exclude.includes(item.row.provider + '::' + item.row.model_key)
    && (maxBudgetInr == null || item.estimated <= Number(maxBudgetInr)));
  if (!scored.length) throw new Error('No eligible provider/model fits the remaining approved INR budget.');
  const costs = scored.map(item => item.estimated);
  const minCost = Math.min(...costs), maxCost = Math.max(...costs);
  for (const item of scored) {
    const costScore = maxCost === minCost ? 1 : 1 - (item.estimated - minCost) / (maxCost - minCost);
    item.score = (costScore + item.capability + item.reliability) / 3;
  }
  scored.sort((a, b) => b.score - a.score || a.estimated - b.estimated
    || a.row.provider.localeCompare(b.row.provider));
  const selected = scored[0];
  return {
    model_ref: selected.row.provider + '::' + selected.row.model_key,
    provider: selected.row.provider,
    estimated_cost_inr: round(selected.estimated),
    score: round(selected.score),
    reason: 'Balanced cost, capability and reliability catalogue score.'
  };
}

export async function getStudioModel(modelRef, options = {}) {
  if (modelRef === 'auto') {
    const selected = await selectStudioModel(options);
    return { ...(await getStudioModel(selected.model_ref)), auto_selected: true, selection: selected };
  }
  const key = parseModelRef(modelRef);
  return withReader(async client => {
    const result = await client.query(`
      SELECT p.provider, p.api_base_url, p.api_key_secret_name, p.gst_rate AS provider_gst_rate,
        m.model_key, m.provider_model_id, m.display_name, m.context_tokens, m.input_inr_per_million,
        m.cached_input_inr_per_million, m.output_inr_per_million, p.gst_rate AS gst_rate,
        m.rate_includes_gst, m.supports_tools, m.supports_streaming, m.pricing_stale,
        studio_private.read_studio_provider_secret(p.api_key_secret_name) AS api_key,
        (SELECT setting_value #>> '{}' FROM studio_private.studio_cost_settings
          WHERE setting_key='usd_inr_fixed_rate') AS usd_inr_fixed_rate
      FROM studio_private.studio_provider_settings p
      JOIN studio_private.studio_model_catalogue m ON m.provider=p.provider
      WHERE p.provider=$1 AND m.model_key=$2 AND p.enabled=true AND m.enabled=true
      LIMIT 1
    `, [key.provider, key.model_key]);
    const model = result.rows[0];
    if (!model) throw new Error('That provider/model is not enabled in the curated Studio catalogue.');
    if (!model.api_key) throw new Error('The selected provider is not configured yet. Add its API key to Supabase Vault.');
    const { api_key, ...safe } = model;
    return { ...safe, api_key, provider_api_key: api_key, model_ref: modelRef };
  });
}

export async function recordStudioChatUsage(model, usage, generationId, cost) {
  if (!cost || !Number.isFinite(cost.total_inr)) return false;
  return withReader(async client => {
    await client.query(`
      INSERT INTO studio_private.studio_chat_usage
        (provider, model, prompt_tokens, completion_tokens, cost_inr, tax_inr, generation_id, metadata)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb)
    `, [
      model.provider, model.provider_model_id,
      cost.prompt_tokens || null, cost.completion_tokens || null,
      cost.cost_inr, cost.tax_inr, generationId || null,
      JSON.stringify({ currency: 'INR', pricing_stale: !!model.pricing_stale })
    ]);
    return true;
  });
}
export async function recordStudioModelHealth(model, succeeded, statusCode = null, latencyMs = null) {
  if (!model?.provider || !model?.model_key || typeof succeeded !== 'boolean') return false;
  return withReader(async client => {
    await client.query(`
      INSERT INTO studio_private.studio_model_health
        (provider, model_key, succeeded, status_code, latency_ms)
      VALUES ($1,$2,$3,$4,$5)
    `, [
      model.provider, model.model_key, succeeded,
      Number.isInteger(statusCode) ? statusCode : null,
      Number.isFinite(Number(latencyMs)) && latencyMs >= 0 ? Math.round(latencyMs) : null
    ]);
    return true;
  });
}
