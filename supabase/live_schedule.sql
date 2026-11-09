-- Official match updates. The service-only lease prevents duplicate source work.
select cron.schedule(
  'alwashm-saff-live', '* * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='alwashm_project_url') || '/functions/v1/saff-live',
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'apikey',(select decrypted_secret from vault.decrypted_secrets where name='alwashm_publishable_key')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 75000
    );
  $job$
);
