import pg from 'pg';
import { BUILD_BUDGETS } from './build-governance.js';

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
  const match = /^(openrouter|sarvam|indierouter|google_ai_studio|groq|nvidia_nim)::([a-z0-9][a-z0-9._-]{0,99})$/i.exec(String(value || ''));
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


function priceNumber(value) {
  if (value === null || value === undefined) return null;
  if (typeof value === 'object') {
    value = value.per_million_tokens ?? value.per_million ?? value.amount ?? value.value;
  }
  const match = String(value).match(/[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/);
  if (!match) return null;
  const parsed = Number(match[0]);
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : null;
}
function pickPrice(pricing, names) {
  for (const name of names) {
    const value = priceNumber(pricing?.[name]);
    if (value !== null) return value;
  }
  return null;
}
export function parseProviderModelPricing(provider, item, fxRate = 93.5725) {
  const pricing = item?.pricing || item?.prices || item?.rate_card || item?.cost || {};
  let input, output, cached;
  if (provider === 'openrouter') {
    const prompt = pickPrice(pricing, ['prompt','input','input_price']);
    const completion = pickPrice(pricing, ['completion','output','output_price']);
    const cacheRead = pickPrice(pricing, ['input_cache_read','cache_read','cached_input']);
    if (prompt === null || completion === null) return null;
    input = prompt * 1_000_000 * Number(fxRate);
    output = completion * 1_000_000 * Number(fxRate);
    cached = cacheRead === null ? null : cacheRead * 1_000_000 * Number(fxRate);
  } else {
    input = pickPrice(pricing, ['input_inr_per_million','input_per_million_tokens','input_per_million','prompt_per_million','input','prompt']);
    output = pickPrice(pricing, ['output_inr_per_million','output_per_million_tokens','output_per_million','completion_per_million','output','completion']);
    cached = pickPrice(pricing, ['cached_input_inr_per_million','cached_input_per_million_tokens','cached_input_per_million','input_cache_read_per_million','cached_input','cache_read']);
    if (input === null || output === null) return null;
  }
  const context = Number(item.context_length ?? item.context_tokens ?? item.context_window);
  return {
    input_inr_per_million: round(input),
    output_inr_per_million: round(output),
    ...(cached === null ? {} : { cached_input_inr_per_million: round(cached) }),
    ...(Number.isFinite(context) && context > 0 ? { context_tokens: Math.round(context) } : {})
  };
}

let pricingRefreshPromise = null;
async function refreshProviderPricing() {
  if (pricingRefreshPromise) return pricingRefreshPromise;
  pricingRefreshPromise = (async () => {
    const due = await withReader(async client => {
      const claimed = await client.query('SELECT * FROM studio_private.claim_due_provider_pricing()');
      if (!claimed.rowCount) return [];
      const fxResult = await client.query(`
        SELECT setting_value #>> '{}' AS rate FROM studio_private.studio_cost_settings
        WHERE setting_key='usd_inr_fixed_rate'
      `);
      const fxRate = Number(fxResult.rows[0]?.rate);
      if (fxRate !== BUILD_BUDGETS.usd_inr_fixed_rate) throw new Error('Frozen USD/INR rate mismatch; pricing refresh was not applied.');
      const work = [];
      for (const provider of claimed.rows) {
        const [secret, models] = await Promise.all([
          client.query('SELECT studio_private.read_studio_provider_secret($1) AS api_key', [provider.api_key_secret_name]),
          client.query(`
            SELECT model_key, provider_model_id FROM studio_private.studio_model_catalogue
            WHERE provider=$1 AND enabled=true
          `, [provider.provider])
        ]);
        work.push({
          ...provider, api_key: secret.rows[0]?.api_key || null,
          models: models.rows, fx_rate: fxRate
        });
      }
      return work;
    });

    await Promise.all(due.map(async provider => {
      try {
        if (!provider.api_key) throw new Error('Provider credential is not configured in Vault.');
        const catalogueUrl = provider.provider === 'google_ai_studio'
          ? 'https://generativelanguage.googleapis.com/v1beta/models'
          : provider.api_base_url.replace(/\/+$/, '') + '/models';
        const catalogueHeaders = provider.provider === 'google_ai_studio'
          ? { 'x-goog-api-key': provider.api_key }
          : provider.api_key ? { Authorization: 'Bearer ' + provider.api_key } : {};
        const response = await fetch(catalogueUrl, {
          headers: catalogueHeaders,
          signal: AbortSignal.timeout(6_000)
        });
        if (!response.ok) throw new Error('Provider catalogue returned HTTP ' + response.status);
        const payload = await response.json();
        const entries = Array.isArray(payload) ? payload : payload.data || payload.models || payload.items || [];
        if (!Array.isArray(entries)) throw new Error('Provider catalogue response has no model array.');
        const updates = [];
        for (const model of provider.models) {
          const entry = entries.find(item => String(item.id ?? item.model_id ?? item.name ?? '').replace(/^models\//, '') === model.provider_model_id.replace(/^models\//, ''));
          if (!entry) continue;
          const rates = parseProviderModelPricing(provider.provider, entry, provider.fx_rate);
          if (rates) updates.push({ model_key: model.model_key, ...rates });
        }
        await withReader(async client => {
          for (const rates of updates) {
            await client.query(
              'SELECT studio_private.apply_provider_model_pricing($1,$2,$3,$4,$5,$6)',
              [provider.provider, rates.model_key, rates.input_inr_per_million,
                rates.cached_input_inr_per_million ?? null, rates.output_inr_per_million, rates.context_tokens ?? null]
            );
          }
          await client.query('SELECT studio_private.finish_provider_pricing_sync($1)', [provider.provider]);
        });
      } catch (error) {
        console.warn('Provider pricing refresh retained last-known rates:', provider.provider, String(error?.message || error));
        await withReader(client => client.query(
          'SELECT studio_private.mark_provider_pricing_stale($1)', [provider.provider]
        )).catch(() => {});
      }
    }));
  })().finally(() => { pricingRefreshPromise = null; });
  return pricingRefreshPromise;
}

export async function listStudioModels() {
  await refreshProviderPricing().catch(error => console.warn('Provider pricing refresh unavailable; using last-known INR rates:', String(error?.message || error)));
  return withReader(async client => {
    const [models, settings] = await Promise.all([
      client.query(`
        SELECT p.provider, p.api_base_url,
          m.model_key, m.provider_model_id, m.display_name, m.context_tokens,
          m.input_inr_per_million, m.cached_input_inr_per_million, m.output_inr_per_million,
          p.gst_rate AS gst_rate, m.rate_includes_gst, m.supports_tools, m.supports_streaming,
          m.pricing_stale, m.metadata, m.enabled AS model_enabled,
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
      const taxLabel = Number(row.gst_rate) > 0 && !row.rate_includes_gst ? ' + ' + (Number(row.gst_rate) * 100) + '% GST' : row.rate_includes_gst ? ' · GST included' : '';
      const providerLabel = row.provider === 'nvidia_nim' ? 'NVIDIA NIM' : row.provider[0].toUpperCase() + row.provider.slice(1);
      const pricingLabel = row.metadata?.pricing_basis === 'shadow_cost_proxy' ? ' · reference rates' : '';
      return {
        id: row.provider + '::' + row.model_key,
        name: providerLabel + ' · ' + row.display_name + ' · ₹' + input + '/₹' + output + ' per 1M' + taxLabel + pricingLabel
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
    const capabilityValue = Number(metadata.capability_score ?? capabilityDefault);
    const capability = Number.isFinite(capabilityValue) ? Math.max(0, Math.min(1, capabilityValue)) : capabilityDefault;
    const observedReliability = (Number(row.health_successes) + 2.5) / (Number(row.health_total) + 5);
    const reliabilityValue = Number(Number(row.health_total) ? observedReliability : (metadata.reliability_score ?? 0.5));
    const reliability = Number.isFinite(reliabilityValue) ? Math.max(0, Math.min(1, reliabilityValue)) : 0.5;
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

export async function resolveStudioModelRef(modelRef, mode = 'build') {
  const requested = String(modelRef || 'default').trim();
  if (requested === 'auto') return 'auto';
  if (requested === 'default') {
    const settingKey = mode === 'chat' ? 'default_chat_model_ref' : 'default_build_model_ref';
    return withReader(async client => {
      const result = await client.query(
        "SELECT setting_value #>> '{}' AS value FROM studio_private.studio_cost_settings WHERE setting_key=$1",
        [settingKey]
      );
      const value = result.rows[0]?.value;
      if (!value) throw new Error('The default ' + mode + ' model is not configured in Supabase.');
      if (value === 'auto') return value;
      parseModelRef(value);
      return value;
    });
  }
  if (requested.includes('::')) {
    parseModelRef(requested);
    return requested;
  }
  return withReader(async client => {
    const result = await client.query(`
      SELECT provider || '::' || model_key AS model_ref
      FROM studio_private.studio_model_catalogue
      WHERE enabled=true AND (provider_model_id=$1 OR model_key=$1)
      ORDER BY CASE WHEN provider='openrouter' THEN 0 ELSE 1 END
      LIMIT 1
    `, [requested]);
    if (!result.rows[0]?.model_ref) throw new Error('The requested legacy model ID is not present in the Supabase-managed catalogue.');
    return result.rows[0].model_ref;
  });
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
    if (Number(model.usd_inr_fixed_rate) !== BUILD_BUDGETS.usd_inr_fixed_rate) throw new Error('The frozen USD/INR rate in Supabase does not match the approved ₹93.5725 rate. Refusing to meter with a changed conversion.');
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
