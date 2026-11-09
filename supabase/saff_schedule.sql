-- Store alwashm_project_url and alwashm_publishable_key in Vault first.
-- Only a publishable key is used to request the fixed official-source refresh.
-- The Edge Function validates it and the service-only SQL lease limits fetching.
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

select cron.schedule(
  'alwashm-saff-refresh',
  '17,47 * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='alwashm_project_url') || '/functions/v1/saff-refresh',
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'apikey',(select decrypted_secret from vault.decrypted_secrets where name='alwashm_publishable_key')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 145000
    );
  $job$
);
