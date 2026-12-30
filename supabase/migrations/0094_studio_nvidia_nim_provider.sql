-- Add NVIDIA NIM as an OpenAI-compatible provider.
-- NVIDIA-hosted free endpoints consume trial credits. The INR rates below are
-- conservative shadow-cost benchmarks from published partner endpoint prices,
-- not NVIDIA trial-credit billing rates; metadata makes this distinction explicit.
ALTER TABLE studio_private.studio_provider_settings
  DROP CONSTRAINT IF EXISTS studio_provider_settings_provider_check;
ALTER TABLE studio_private.studio_provider_settings
  ADD CONSTRAINT studio_provider_settings_provider_check
  CHECK (provider IN ('openrouter','sarvam','indierouter','google_ai_studio','groq','nvidia_nim'));

ALTER TABLE studio_private.studio_chat_usage
  DROP CONSTRAINT IF EXISTS studio_chat_usage_provider_check;
ALTER TABLE studio_private.studio_chat_usage
  ADD CONSTRAINT studio_chat_usage_provider_check
  CHECK (provider IN ('openrouter','sarvam','indierouter','google_ai_studio','groq','nvidia_nim'));

INSERT INTO studio_private.studio_provider_settings
  (provider,enabled,api_base_url,api_key_secret_name,gst_rate,pricing_last_synced_at,pricing_stale)
VALUES
  ('nvidia_nim',true,'https://integrate.api.nvidia.com/v1','airline_studio_nvidia_nim_api_key',0,now(),false)
ON CONFLICT (provider) DO UPDATE SET
  enabled=EXCLUDED.enabled,
  api_base_url=EXCLUDED.api_base_url,
  api_key_secret_name=EXCLUDED.api_key_secret_name,
  gst_rate=0,
  pricing_last_synced_at=now(),
  pricing_stale=false,
  updated_at=now();

CREATE OR REPLACE FUNCTION studio_private.read_studio_provider_secret(p_name text)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_secret text;
BEGIN
 IF p_name NOT IN (
   'airline_studio_openrouter_api_key',
   'airline_studio_sarvam_api_key',
   'airline_studio_indierouter_api_key',
   'airline_studio_google_ai_studio_api_key',
   'airline_studio_groq_api_key',
   'airline_studio_nvidia_nim_api_key'
 ) THEN RETURN NULL; END IF;
 EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1'
   INTO v_secret USING p_name;
 RETURN v_secret;
END; $$;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION studio_private.read_studio_provider_secret(text) TO studio_history_access;

-- Reference prices are the public partner endpoint rates (USD per 1M tokens)
-- converted at the project's frozen FX rate ₹93.5725/USD. NVIDIA's free trial
-- endpoint deducts credits separately; these figures are internal budget proxies.
INSERT INTO studio_private.studio_model_catalogue
  (provider,model_key,provider_model_id,display_name,enabled,supports_tools,supports_streaming,
   context_tokens,input_inr_per_million,cached_input_inr_per_million,output_inr_per_million,
   rate_includes_gst,pricing_updated_at,pricing_stale,metadata)
VALUES
  ('nvidia_nim','nemotron-3-5-lightning-30b-a3b','nvidia/nemotron-3.5-lightning-30b-a3b',
   'Nemotron 3.5 Lightning 30B A3B',true,true,true,1048576,
   4.678625,4.678625,14.9716,false,now(),false,
   '{"pricing_basis":"shadow_cost_proxy","pricing_source":"CoreWeave public partner endpoint price","usd_input_per_million":0.05,"usd_output_per_million":0.16,"fx_usd_inr":93.5725,"nvidia_trial_credit_billing":"not represented by this INR proxy","free_endpoint":true}'::jsonb),
  ('nvidia_nim','nemotron-3-5-super-vl-120b-a12b','nvidia/nemotron-3.5-super-vl-120b-a12b',
   'Nemotron 3.5 Super VL 120B A12B',true,true,true,262144,
   14.035875,14.035875,43.958075,false,now(),false,
   '{"pricing_basis":"shadow_cost_proxy","pricing_source":"CoreWeave public partner endpoint price","usd_input_per_million":0.15,"usd_output_per_million":0.47,"fx_usd_inr":93.5725,"nvidia_trial_credit_billing":"not represented by this INR proxy","free_endpoint":true}'::jsonb)
ON CONFLICT (provider,model_key) DO UPDATE SET
  provider_model_id=EXCLUDED.provider_model_id,
  display_name=EXCLUDED.display_name,
  enabled=true,
  supports_tools=true,
  supports_streaming=true,
  context_tokens=EXCLUDED.context_tokens,
  input_inr_per_million=EXCLUDED.input_inr_per_million,
  cached_input_inr_per_million=EXCLUDED.cached_input_inr_per_million,
  output_inr_per_million=EXCLUDED.output_inr_per_million,
  rate_includes_gst=false,
  pricing_updated_at=now(),
  pricing_stale=false,
  metadata=EXCLUDED.metadata,
  updated_at=now();

CREATE OR REPLACE FUNCTION studio_private.claim_due_provider_pricing()
RETURNS TABLE(provider text, api_base_url text, api_key_secret_name text)
LANGUAGE plpgsql SET search_path = '' AS $function$
DECLARE v_row record;
BEGIN
 FOR v_row IN
  UPDATE studio_private.studio_provider_settings p
  SET pricing_last_synced_at=now(), pricing_stale=true, updated_at=now()
  WHERE p.enabled=true
    AND p.provider NOT IN ('google_ai_studio','groq','nvidia_nim')
    AND EXISTS (
      SELECT 1 FROM studio_private.studio_model_catalogue m
      WHERE m.provider=p.provider AND m.enabled=true
    )
    AND studio_private.read_studio_provider_secret(p.api_key_secret_name) IS NOT NULL
    AND (p.pricing_last_synced_at IS NULL OR p.pricing_last_synced_at < now() - interval '24 hours')
  RETURNING p.provider,p.api_base_url,p.api_key_secret_name
 LOOP
  UPDATE studio_private.studio_model_catalogue
  SET pricing_stale=true,updated_at=now()
  WHERE studio_model_catalogue.provider=v_row.provider AND enabled=true;
  provider:=v_row.provider;
  api_base_url:=v_row.api_base_url;
  api_key_secret_name:=v_row.api_key_secret_name;
  RETURN NEXT;
 END LOOP;
END;
$function$;
