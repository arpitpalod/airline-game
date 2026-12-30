-- Google AI Studio and Groq expose model IDs through their catalogue APIs,
-- but their /models responses do not publish token prices. Their INR-inclusive
-- rates are therefore owner-curated in studio_model_catalogue and must not be
-- marked stale by the automated provider-pricing refresh.
CREATE OR REPLACE FUNCTION studio_private.claim_due_provider_pricing()
RETURNS TABLE(provider text, api_base_url text, api_key_secret_name text)
LANGUAGE plpgsql SET search_path = '' AS $function$
DECLARE
 v_row record;
BEGIN
 FOR v_row IN
  UPDATE studio_private.studio_provider_settings p
  SET pricing_last_synced_at=now(), pricing_stale=true, updated_at=now()
  WHERE p.enabled=true
    AND p.provider NOT IN ('google_ai_studio','groq')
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
