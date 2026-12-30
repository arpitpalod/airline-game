-- Add Google AI Studio (Gemini API) and Groq as OpenAI-compatible inference providers.
-- Model catalogue rows and verified INR rates remain owner-managed in Supabase Table Editor.
ALTER TABLE studio_private.studio_provider_settings DROP CONSTRAINT IF EXISTS studio_provider_settings_provider_check;
ALTER TABLE studio_private.studio_provider_settings ADD CONSTRAINT studio_provider_settings_provider_check
 CHECK (provider IN ('openrouter','sarvam','indierouter','google_ai_studio','groq'));
ALTER TABLE studio_private.studio_chat_usage DROP CONSTRAINT IF EXISTS studio_chat_usage_provider_check;
ALTER TABLE studio_private.studio_chat_usage ADD CONSTRAINT studio_chat_usage_provider_check
 CHECK (provider IN ('openrouter','sarvam','indierouter','google_ai_studio','groq'));
INSERT INTO studio_private.studio_provider_settings (provider,enabled,api_base_url,api_key_secret_name,gst_rate) VALUES
 ('google_ai_studio',true,'https://generativelanguage.googleapis.com/v1beta/openai','airline_studio_google_ai_studio_api_key',0),
 ('groq',true,'https://api.groq.com/openai/v1','airline_studio_groq_api_key',0)
ON CONFLICT (provider) DO UPDATE SET enabled=EXCLUDED.enabled,api_base_url=EXCLUDED.api_base_url,api_key_secret_name=EXCLUDED.api_key_secret_name,updated_at=now();
CREATE OR REPLACE FUNCTION studio_private.read_studio_provider_secret(p_name text)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_secret text;
BEGIN
 IF p_name NOT IN ('airline_studio_openrouter_api_key','airline_studio_sarvam_api_key','airline_studio_indierouter_api_key','airline_studio_google_ai_studio_api_key','airline_studio_groq_api_key') THEN RETURN NULL; END IF;
 EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_secret USING p_name;
 RETURN v_secret;
END; $$;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION studio_private.read_studio_provider_secret(text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION studio_private.read_studio_provider_secret(text) TO studio_history_access;
CREATE OR REPLACE FUNCTION studio_private.apply_provider_model_pricing(p_provider text,p_model_key text,p_input numeric,p_cached numeric,p_output numeric,p_context integer)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = '' AS $fn$
BEGIN
 IF p_provider NOT IN ('openrouter','sarvam','indierouter','google_ai_studio','groq') OR p_input IS NULL OR p_input < 0 OR p_output IS NULL OR p_output < 0 OR (p_cached IS NOT NULL AND p_cached < 0) THEN RAISE EXCEPTION 'Invalid provider pricing update.'; END IF;
 UPDATE studio_private.studio_model_catalogue SET input_inr_per_million=p_input,cached_input_inr_per_million=COALESCE(p_cached,cached_input_inr_per_million),output_inr_per_million=p_output,context_tokens=COALESCE(p_context,context_tokens),pricing_updated_at=now(),pricing_stale=false,updated_at=now() WHERE provider=p_provider AND model_key=p_model_key AND enabled=true;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown provider/model pricing target.'; END IF;
END; $fn$;
REVOKE ALL ON FUNCTION studio_private.apply_provider_model_pricing(text,text,numeric,numeric,numeric,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION studio_private.apply_provider_model_pricing(text,text,numeric,numeric,numeric,integer) TO studio_history_access;
