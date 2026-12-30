-- Provider-neutral INR cost governance and curated inference catalogue.
-- One frozen conversion preserves the existing USD-denominated purchasing-power limits.
-- Legacy USD columns remain for audit/history; application runtime moves to INR columns.
CREATE TABLE IF NOT EXISTS studio_private.studio_provider_settings (
  provider text PRIMARY KEY CHECK (provider IN ('openrouter','sarvam','indierouter')),
  enabled boolean NOT NULL DEFAULT true,
  api_base_url text NOT NULL,
  api_key_secret_name text NOT NULL,
  gst_rate numeric(6,5) NOT NULL DEFAULT 0 CHECK (gst_rate >= 0 AND gst_rate <= 1),
  default_chat_model text,
  default_build_model text,
  pricing_last_synced_at timestamptz,
  pricing_stale boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS studio_private.studio_model_catalogue (
  provider text NOT NULL REFERENCES studio_private.studio_provider_settings(provider) ON DELETE CASCADE,
  model_key text NOT NULL,
  provider_model_id text NOT NULL,
  display_name text NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  supports_tools boolean NOT NULL DEFAULT true,
  supports_streaming boolean NOT NULL DEFAULT true,
  context_tokens integer,
  input_inr_per_million numeric(18,8) NOT NULL CHECK (input_inr_per_million >= 0),
  cached_input_inr_per_million numeric(18,8) NOT NULL DEFAULT 0 CHECK (cached_input_inr_per_million >= 0),
  output_inr_per_million numeric(18,8) NOT NULL CHECK (output_inr_per_million >= 0),
  gst_rate numeric(6,5) NOT NULL CHECK (gst_rate >= 0 AND gst_rate <= 1),
  rate_includes_gst boolean NOT NULL DEFAULT false,
  pricing_updated_at timestamptz,
  pricing_stale boolean NOT NULL DEFAULT true,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (provider, model_key),
  UNIQUE (provider, provider_model_id)
);
CREATE TABLE IF NOT EXISTS studio_private.studio_cost_settings (
  setting_key text PRIMARY KEY,
  setting_value jsonb NOT NULL,
  locked boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO studio_private.studio_cost_settings(setting_key,setting_value,locked) VALUES
 ('usd_inr_fixed_rate','93.5725'::jsonb,true),
 ('currency','"INR"'::jsonb,true),
 ('child_hard_cap_inr','23.393125'::jsonb,true),
 ('master_hard_cap_inr','46.78625'::jsonb,true),
 ('warning_threshold','0.70'::jsonb,true),
 ('approval_threshold','0.85'::jsonb,true),
 ('hard_stop_threshold','1.0'::jsonb,true),
 ('max_attempts_per_child','3'::jsonb,true),
 ('default_chat_model_ref','"openrouter::deepseek-v4.1-flash"'::jsonb,true),
 ('default_build_model_ref','"openrouter::deepseek-v4.1-flash"'::jsonb,true)
ON CONFLICT (setting_key) DO NOTHING;
INSERT INTO studio_private.studio_provider_settings
(provider,enabled,api_base_url,api_key_secret_name,gst_rate,default_chat_model,default_build_model) VALUES
 ('openrouter',true,'https://openrouter.ai/api/v1','airline_studio_openrouter_api_key',0,'deepseek/deepseek-v4.1-flash-1214','deepseek/deepseek-v4.1-flash-1214'),
 ('sarvam',true,'https://api.sarvam.ai/v2','airline_studio_sarvam_api_key',0.18,'deepseekv4.1-flash-1214','deepseekv4.1-flash-1214'),
 ('indierouter',true,'https://api.indierouter.ai/v1','airline_studio_indierouter_api_key',0.18,'deepseek-v4.1-flash','deepseek-v4.1-flash')
ON CONFLICT (provider) DO NOTHING;
-- Rates are INR per million tokens. OpenRouter rates use the frozen ₹93.5725/USD conversion.
-- Sarvam and IndieRouter publish ex-GST rates; configured GST is applied by the metering layer.
INSERT INTO studio_private.studio_model_catalogue
(provider,model_key,provider_model_id,display_name,context_tokens,input_inr_per_million,cached_input_inr_per_million,output_inr_per_million,gst_rate,rate_includes_gst,pricing_updated_at,pricing_stale,metadata) VALUES
 ('openrouter','deepseek-v4.1-flash','deepseek/deepseek-v4.1-flash-1214','DeepSeek V4.1 Flash 1214',1048576,1.40358750,0.02807175,5.61435000,0,false,now(),false,'{"source":"OpenRouter model pricing","tool_calling":true}'),
 ('openrouter','glm-5.3-flash','z-ai/glm-5.3-flash','GLM 5.3 Flash',1048576,3.93004500,0,17.21734000,0,false,now(),false,'{"source":"OpenRouter model pricing","tool_calling":true}'),
 ('openrouter','qwen4-35b-a3b','qwen/qwen4-35b-a3b','Qwen4 35B-A3B',262144,1.87145000,0,14.03587500,0,false,now(),false,'{"source":"OpenRouter model pricing","tool_calling":true}'),
 ('sarvam','deepseek-v4.1-flash','deepseekv4.1-flash-1214','DeepSeek V4.1 Flash 1214',1048576,14,0.25,55,0.18,false,now(),false,'{"source":"Sarvam Token Factory rate card","tool_calling":true}'),
 ('sarvam','glm-5.3-flash','glm5.3-flash','GLM 5.3 Flash',1048576,13.5,2.5,45,0.18,false,now(),false,'{"source":"Sarvam Token Factory rate card","tool_calling":true}'),
 ('sarvam','sarvam-105b','sarvam-105b','Sarvam 105B',131072,10,0,25,0.18,false,now(),false,'{"source":"Sarvam Token Factory rate card","tool_calling":true}'),
 ('indierouter','deepseek-v4.1-flash','deepseek-v4.1-flash','DeepSeek V4.1 Flash 1214',262144,7.5,0.3,52,0.18,false,now(),false,'{"source":"IndieRouter rate card","tool_calling":true}'),
 ('indierouter','glm-5.3-flash','glm-5.3-flash','GLM 5.3 Flash',262144,8.5,1.7,28,0.18,false,now(),false,'{"source":"IndieRouter rate card","tool_calling":true}'),
 ('indierouter','qwen4-35b-a3b','qwen4-35b-a3b','Qwen4 35B-A3B',262144,6,1,25,0.18,false,now(),false,'{"source":"IndieRouter rate card","tool_calling":true}')
ON CONFLICT (provider,model_key) DO NOTHING;
ALTER TABLE studio_private.build_runs
 ADD COLUMN IF NOT EXISTS master_cap_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS master_spent_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS master_reserved_inr numeric(18,8);
ALTER TABLE studio_private.build_tasks
 ADD COLUMN IF NOT EXISTS child_cap_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS spent_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS reserved_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS provider_retry_count smallint NOT NULL DEFAULT 0 CHECK (provider_retry_count BETWEEN 0 AND 2);
ALTER TABLE studio_private.build_generations
 ADD COLUMN IF NOT EXISTS reserved_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS actual_inr numeric(18,8),
 ADD COLUMN IF NOT EXISTS provider text,
 ADD COLUMN IF NOT EXISTS tax_inr numeric(18,8) NOT NULL DEFAULT 0;
ALTER TABLE studio_private.build_gateway_sessions
 ADD COLUMN IF NOT EXISTS provider text NOT NULL DEFAULT 'openrouter';
UPDATE studio_private.build_runs SET
 master_cap_inr=round(master_cap_usd*93.5725,8),
 master_spent_inr=round(master_spent_usd*93.5725,8),
 master_reserved_inr=round(master_reserved_usd*93.5725,8)
WHERE master_cap_inr IS NULL OR master_spent_inr IS NULL OR master_reserved_inr IS NULL;
UPDATE studio_private.build_tasks SET
 child_cap_inr=round(child_cap_usd*93.5725,8),
 spent_inr=round(spent_usd*93.5725,8),
 reserved_inr=round(reserved_usd*93.5725,8)
WHERE child_cap_inr IS NULL OR spent_inr IS NULL OR reserved_inr IS NULL;
UPDATE studio_private.build_generations SET
 reserved_inr=round(reserved_usd*93.5725,8),
 actual_inr=CASE WHEN actual_usd IS NULL THEN NULL ELSE round(actual_usd*93.5725,8) END,
 provider=COALESCE(provider,'openrouter')
WHERE reserved_inr IS NULL OR provider IS NULL;
ALTER TABLE studio_private.build_runs
 ALTER COLUMN master_cap_inr SET NOT NULL,
 ALTER COLUMN master_spent_inr SET DEFAULT 0,
 ALTER COLUMN master_spent_inr SET NOT NULL,
 ALTER COLUMN master_reserved_inr SET DEFAULT 0,
 ALTER COLUMN master_reserved_inr SET NOT NULL,
 ALTER COLUMN master_cap_inr SET DEFAULT 46.78625;
ALTER TABLE studio_private.build_tasks
 ALTER COLUMN child_cap_inr SET NOT NULL,
 ALTER COLUMN spent_inr SET DEFAULT 0,
 ALTER COLUMN spent_inr SET NOT NULL,
 ALTER COLUMN reserved_inr SET DEFAULT 0,
 ALTER COLUMN reserved_inr SET NOT NULL,
 ALTER COLUMN child_cap_inr SET DEFAULT 23.393125;
ALTER TABLE studio_private.build_generations
 ALTER COLUMN reserved_inr SET NOT NULL,
 ALTER COLUMN reserved_inr SET DEFAULT 0;
CREATE TABLE IF NOT EXISTS studio_private.studio_chat_usage (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 provider text NOT NULL CHECK (provider IN ('openrouter','sarvam','indierouter')),
 model text NOT NULL,
 prompt_tokens bigint,
 completion_tokens bigint,
 cost_inr numeric(18,8) NOT NULL CHECK (cost_inr >= 0),
 tax_inr numeric(18,8) NOT NULL DEFAULT 0 CHECK (tax_inr >= 0),
 generation_id text,
 created_at timestamptz NOT NULL DEFAULT now(),
 metadata jsonb NOT NULL DEFAULT '{}'::jsonb
);
CREATE INDEX IF NOT EXISTS studio_chat_usage_created_idx ON studio_private.studio_chat_usage(created_at DESC);
CREATE TABLE IF NOT EXISTS studio_private.studio_model_health (
 id bigserial PRIMARY KEY,
 provider text NOT NULL,
 model_key text NOT NULL,
 succeeded boolean NOT NULL,
 status_code integer,
 latency_ms integer CHECK (latency_ms IS NULL OR latency_ms >= 0),
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY (provider, model_key)
   REFERENCES studio_private.studio_model_catalogue(provider, model_key) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS studio_model_health_recent_idx
 ON studio_private.studio_model_health(provider, model_key, created_at DESC);
CREATE INDEX IF NOT EXISTS studio_model_catalogue_enabled_idx ON studio_private.studio_model_catalogue(provider,enabled);
-- Narrow allow-list secret reader. The app role gets no direct SELECT on Vault's decrypted view.
CREATE OR REPLACE FUNCTION studio_private.read_studio_provider_secret(p_name text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
 v_secret text;
BEGIN
 IF p_name NOT IN (
  'airline_studio_openrouter_api_key',
  'airline_studio_sarvam_api_key',
  'airline_studio_indierouter_api_key'
 ) THEN
  RETURN NULL;
 END IF;
 EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1'
   INTO v_secret USING p_name;
 RETURN v_secret;
END;
$$;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION studio_private.read_studio_provider_secret(text) TO studio_history_access;
CREATE OR REPLACE FUNCTION studio_private.claim_due_provider_pricing()
RETURNS TABLE(provider text, api_base_url text, api_key_secret_name text)
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
 v_row record;
BEGIN
 FOR v_row IN
  UPDATE studio_private.studio_provider_settings p
  SET pricing_last_synced_at=now(), pricing_stale=true, updated_at=now()
  WHERE p.enabled=true
    AND studio_private.read_studio_provider_secret(p.api_key_secret_name) IS NOT NULL
    AND (p.pricing_last_synced_at IS NULL OR p.pricing_last_synced_at < now() - interval '24 hours')
  RETURNING p.provider, p.api_base_url, p.api_key_secret_name
 LOOP
  UPDATE studio_private.studio_model_catalogue
  SET pricing_stale=true, updated_at=now()
  WHERE studio_model_catalogue.provider=v_row.provider AND enabled=true;
  provider := v_row.provider;
  api_base_url := v_row.api_base_url;
  api_key_secret_name := v_row.api_key_secret_name;
  RETURN NEXT;
 END LOOP;
END;
$fn$;

CREATE OR REPLACE FUNCTION studio_private.apply_provider_model_pricing(
 p_provider text, p_model_key text, p_input numeric, p_cached numeric,
 p_output numeric, p_context integer
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $fn$
BEGIN
 IF p_provider NOT IN ('openrouter','sarvam','indierouter')
   OR p_input IS NULL OR p_input < 0 OR p_output IS NULL OR p_output < 0
   OR (p_cached IS NOT NULL AND p_cached < 0) THEN
  RAISE EXCEPTION 'Invalid provider pricing update.';
 END IF;
 UPDATE studio_private.studio_model_catalogue
 SET input_inr_per_million=p_input,
     cached_input_inr_per_million=COALESCE(p_cached,cached_input_inr_per_million),
     output_inr_per_million=p_output,
     context_tokens=COALESCE(p_context,context_tokens),
     pricing_updated_at=now(), pricing_stale=false, updated_at=now()
 WHERE provider=p_provider AND model_key=p_model_key AND enabled=true;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown provider/model pricing target.'; END IF;
END;
$fn$;

CREATE OR REPLACE FUNCTION studio_private.finish_provider_pricing_sync(p_provider text)
RETURNS void
LANGUAGE sql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $fn$
 UPDATE studio_private.studio_provider_settings p
 SET pricing_stale=EXISTS (
   SELECT 1 FROM studio_private.studio_model_catalogue m
   WHERE m.provider=p_provider AND m.enabled=true AND m.pricing_stale=true
 ), updated_at=now()
 WHERE p.provider=p_provider
$fn$;

CREATE OR REPLACE FUNCTION studio_private.mark_provider_pricing_stale(p_provider text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $fn$
BEGIN
 UPDATE studio_private.studio_model_catalogue
 SET pricing_stale=true, updated_at=now()
 WHERE provider=p_provider AND enabled=true;
 UPDATE studio_private.studio_provider_settings
 SET pricing_stale=true, updated_at=now()
 WHERE provider=p_provider;
END;
$fn$;

REVOKE ALL ON FUNCTION studio_private.claim_due_provider_pricing() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION studio_private.apply_provider_model_pricing(text,text,numeric,numeric,numeric,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION studio_private.finish_provider_pricing_sync(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION studio_private.mark_provider_pricing_stale(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION studio_private.claim_due_provider_pricing() TO studio_history_access;
GRANT EXECUTE ON FUNCTION studio_private.apply_provider_model_pricing(text,text,numeric,numeric,numeric,integer) TO studio_history_access;
GRANT EXECUTE ON FUNCTION studio_private.finish_provider_pricing_sync(text) TO studio_history_access;
GRANT EXECUTE ON FUNCTION studio_private.mark_provider_pricing_stale(text) TO studio_history_access;
REVOKE ALL ON studio_private.studio_provider_settings,studio_private.studio_model_catalogue,studio_private.studio_cost_settings,studio_private.studio_chat_usage FROM PUBLIC;
GRANT SELECT ON studio_private.studio_provider_settings,studio_private.studio_model_catalogue TO studio_history_access;
REVOKE INSERT,UPDATE,DELETE ON studio_private.studio_provider_settings,studio_private.studio_model_catalogue FROM studio_history_access;
GRANT UPDATE (pricing_last_synced_at, pricing_stale, updated_at)
 ON studio_private.studio_provider_settings TO studio_history_access;
GRANT UPDATE (input_inr_per_million, cached_input_inr_per_million, output_inr_per_million,
              context_tokens, pricing_updated_at, pricing_stale, updated_at)
 ON studio_private.studio_model_catalogue TO studio_history_access;
GRANT SELECT ON studio_private.studio_cost_settings TO studio_history_access;
GRANT SELECT,INSERT ON studio_private.studio_chat_usage TO studio_history_access;
GRANT SELECT,INSERT ON studio_private.studio_model_health TO studio_history_access;
GRANT USAGE,SELECT ON SEQUENCE studio_private.studio_model_health_id_seq TO studio_history_access;
