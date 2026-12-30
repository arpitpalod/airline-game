-- Extend the provider allowlist without changing the existing INR budget policy.
-- Provider settings and the curated model catalogue remain Supabase-managed data.
ALTER TABLE studio_private.studio_provider_settings
  DROP CONSTRAINT IF EXISTS studio_provider_settings_provider_check;
ALTER TABLE studio_private.studio_provider_settings
  ADD CONSTRAINT studio_provider_settings_provider_check
  CHECK (provider IN ('openrouter','sarvam','indierouter','googleai','groq'));

ALTER TABLE studio_private.studio_chat_usage
  DROP CONSTRAINT IF EXISTS studio_chat_usage_provider_check;
ALTER TABLE studio_private.studio_chat_usage
  ADD CONSTRAINT studio_chat_usage_provider_check
  CHECK (provider IN ('openrouter','sarvam','indierouter','googleai','groq'));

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
    'airline_studio_indierouter_api_key',
    'airline_studio_googleai_api_key',
    'airline_studio_groq_api_key'
  ) THEN
    RETURN NULL;
  END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1'
    INTO v_secret USING p_name;
  RETURN v_secret;
END;
$$;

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
  IF p_provider NOT IN ('openrouter','sarvam','indierouter','googleai','groq')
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
