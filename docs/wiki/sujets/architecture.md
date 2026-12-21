---
maj: 2026-12-19
sources: [supabase/migrations, apps/mobile/lib, docs/SECURITE.md]
---
# Architecture

- **App** : Flutter 3.50 (Android, iOS, web), Riverpod, GoRouter. `lib/features` : un fichier par domaine ; `lib/admin` : back-office compilé à part.
- **Serveur** : Supabase. Tables dans le schéma privé `app`. Chaque fonction exposée est une fonction `predvibe_rpc.*` (SECURITY DEFINER) appelée par une enveloppe `public.*` en `BEGIN ATOMIC` qui passe d'abord par `predvibe_rpc.budget('<action>')` (quotas par minute).
- **Piège** : une enveloppe qui appelle `budget()` doit être VOLATILE, sinon PostgREST l'exécute en lecture seule et l'écriture du quota échoue (bug du 19/12, migration 20261219110000).
- **Tâche de chaque minute** : `app.tick()` règle les matchs, puis enchaîne des étapes isolées (rappels, recharge du lundi, saisons, ligues, défis, nettoyage). Une étape en erreur laisse une clé `error:<étape>` dans `app.jobs`.
- **Tests** : `tools/acceptance.test.ts` (67 tests serveur sur une base locale jetable) et `apps/mobile/test` (38 tests d'interface, dont tous les écrans à 320 et 360 px).
- **Appliquer une migration** : les ports Postgres sont bloqués depuis le poste ; passer par `npx supabase db query --remote=<projet> -f <fichier>` dans une transaction, puis ajouter la ligne dans `supabase_migrations.schema_migrations`.
- **Contrôle avant de dire « tout est en production »** (leçon du 21/12) : comparer (1) les branches distantes avec `main`, (2) `ls supabase/migrations` avec `supabase_migrations.schema_migrations`, (3) la date de déploiement des fonctions avec `git log -- supabase/functions`. Ce jour-là, une branche, la migration `sportsdataverse_cfb` et la fonction `sync` (version du 17/12) avaient été oubliées.
