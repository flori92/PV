-- Suites de l'audit Supabase : chemin de recherche figé sur les fonctions internes, pg_net hors du schéma public.
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'app'::regnamespace loop
    execute format('alter function %s set search_path = app, pg_temp', f.sig);
  end loop;
  if exists (select 1 from pg_extension e join pg_namespace n on n.oid = e.extnamespace where extname = 'pg_net' and nspname = 'public') then
    drop extension pg_net;
    create extension pg_net with schema extensions;
  end if;
end $$;
