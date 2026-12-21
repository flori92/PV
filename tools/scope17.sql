-- Réversible. Les rencontres historiques et les pronostics restent intacts.
-- La file de synchro et les trois RPC de découverte respectent c.enabled.
update app.competitions
set enabled = false
where enabled and sport in ('afl','netball','badminton','field_hockey','table_tennis','lacrosse','darts','snooker')
returning id, sport, name;
