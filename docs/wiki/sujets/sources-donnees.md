---
maj: 2026-12-19
sources: [docs/SOURCES.md, supabase/functions/sync]
---
# Sources de données

Détail complet dans [docs/SOURCES.md](../../SOURCES.md). Les connecteurs gratuits alimentent calendriers, scores et logos (535 logos sur 757 équipes au 18/12 ; un interrupteur du back-office les coupe avant une publication en store).

Limites connues : pas de compositions ni de statistiques de joueurs complètes gratuitement (voir [modes-de-jeu](modes-de-jeu.md)). Ne jamais inventer un résultat : un score douteux part en revue.

## API-Sports / API-Football : en pause depuis le 21/12/2026
Compte suspendu par le fournisseur le 19/12 vers 17 h 30 UTC, pour les huit sports (même clé). Motif non communiqué ; hypothèse principale : les adresses de sortie partagées de Supabase, vues comme plusieurs comptes gratuits ([article du fournisseur](https://www.api-football.com/news/post/avoid-rate-limit-and-suspension-issues-with-shared-ips)). Les huit sources `api-*` sont passées de TEST à BLOCKED, avec trace dans l'audit.

- **Effet** : 33 matchs de basket, handball et hockey du 18 au 20/12 restés sans résultat final ; aucun ticket ni pronostic dessus. Le football continue avec football-data.org, les autres sports avec TheSportsDB seul.
- **Reprise** : une fois le compte rétabli, repasser les sources en TEST dans le back-office, onglet « Sources ». Ne jamais créer un second compte. Avant de reprendre, étaler les appels : le relevé quotidien interroge sept sports en quelques secondes.
