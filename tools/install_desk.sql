-- After deploying vibe-desk and creating the private Storage bucket.
do $$
begin
  if not exists (select 1 from storage.buckets where id='predvibe-desk' and not public)
     or not exists (select 1 from vault.decrypted_secrets where name='project_url' and decrypted_secret like 'https://%.supabase.co')
     or not exists (select 1 from vault.decrypted_secrets where name='sync_secret' and length(decrypted_secret)>=32)
  then raise exception 'Missing private bucket or Vault configuration'; end if;
end $$;

select cron.schedule('predvibe-desk', '*/5 * * * *', $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name='project_url') || '/functions/v1/vibe-desk',
    headers := jsonb_build_object('Content-Type','application/json','x-sync-secret',
      (select decrypted_secret from vault.decrypted_secrets where name='sync_secret')),
    body := '{"action":"tick"}'::jsonb,
    timeout_milliseconds := 100000
  );
$job$);

select cron.schedule('predvibe-coverage','17 * * * *',$job$select app.sample_coverage();$job$);
