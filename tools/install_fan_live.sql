-- Run after the migration and deployment of fan-live. Re-running updates the job.
do $$
begin
  if not exists(select from vault.decrypted_secrets where name='project_url' and decrypted_secret like 'https://%.supabase.co')
    or not exists(select from vault.decrypted_secrets where name='sync_secret' and length(decrypted_secret)>=32)
  then raise exception 'Missing Vault configuration'; end if;
end $$;

select cron.schedule('predvibe-fan-live','* * * * *',$job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name='project_url') || '/functions/v1/fan-live',
    headers := jsonb_build_object('Content-Type','application/json','x-sync-secret',
      (select decrypted_secret from vault.decrypted_secrets where name='sync_secret')),
    body := '{"action":"tick"}'::jsonb,
    timeout_milliseconds := 55000
  )
  where not exists(select from app.fan_identity) or exists(select from app.fan_devices)
    or exists(select from app.fixtures f join app.competitions c on c.id=f.competition_id and c.enabled and c.sport='football'
      where f.status in ('scheduled','live','finished') and not f.hidden and not f.suspended
        and f.kickoff between now()-interval '4 hours' and now()+interval '75 minutes');
$job$);
