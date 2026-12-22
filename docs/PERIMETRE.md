# Périmètre et écarts avec le cahier des charges V1.1

## Réalisé

P0 : inscription adulte, FR/EN, profil, portefeuille, calendrier, pronostics simples, règlement, historique, XP, VibeRank, ligues privées, invitations, amis, blocage, administration, modération, réglages, export et suppression du compte.

P1 : combinés, tickets simples groupés (un par match), duels, coupes à élimination, ligues publiques, trophées, fil social avec réactions, statistiques, notifications dans l'app (dont rappel des favoris jusqu'à une heure avant le match). Multisport (P2) : 17 disciplines ciblées dont 5 agendas informatifs, calendriers TheSportsDB, VibeRank jusqu’à 5 matchs par journée tous sports confondus.

Annexe data V1.1 : sources à statut et quotas, direct en lecture seule, rapprochement et conflits, carrousel d'accueil classé par le serveur (pondérations 35/25/20/10/10), épinglage et retrait avec motif, expiration et journal. Discussion de ligue (P2 en V1.0, demandée par l'écran 07 de la V1.1).

Résidence déclarée : pays obligatoire, ville facultative, un changement tous les 30 jours. Elle sert aux classements pays, ville et continent et aux coupes réservées à une zone, jamais au calendrier. La ville n'apparaît que dans le classement de cette ville et sur les coupes locales créées par le joueur.

Logos des clubs : affichés par défaut, coupés par un interrupteur du back-office (Sources). Les droits sont à vérifier avant une publication en store.

## Choix différents du cahier

| Cahier | Réalisé | Raison |
| --- | --- | --- |
| NestJS, BullMQ, Redis | Fonctions PostgreSQL sur Supabase, pg_cron | Verrous et transactions au même endroit que les soldes, un seul service à exploiter. Les routes REST deviennent des appels `/rest/v1/rpc/<fonction>` |
| Next.js pour l'admin | Flutter web, point d'entrée séparé | Un seul langage |
| Dio, Drift | Client Supabase, cache clé-valeur | Le hors ligne est en lecture seule |
| WebSocket | Rechargement chaque minute à l'écran | Repli prévu par le cahier, suffisant sans direct |
| Matchs classés fixés par l'administrateur | Sélection automatique hebdomadaire, équilibrée entre compétitions | Aucune intervention nécessaire |
| Coupe : phase de groupes ou élimination | Élimination seulement | |

## Non réalisé

- Notifications push : demandent un compte Firebase et un certificat Apple.
- Marchés P1 : mi-temps, buteur, handicap, qualification. La source ne fournit pas ces données de façon fiable.
- Compositions et statistiques de match en direct, F1 / motorsport, VibeAI, ligues d'entreprise (P2). Tennis, combat et esport sont au catalogue ; la qualité des calendriers dépend de TheSportsDB.
- Lien d'invitation web universel : demande un nom de domaine. Le lien `predvibe://invite/CODE` et le code fonctionnent.
- Annexe data : diffusion Realtime (remplacée par un rechargement chaque minute), BALLDONTLIE, PandaScore, Jolpica, photos Wikimedia, événements et compositions.
- Double validation des barèmes : ils se modifient par migration, donc par revue de code.
- Contrat OpenAPI versionné. Les fonctions et leurs paramètres sont documentés par les migrations `api`, `social` et `admin`.

## Expérience joueur V2

Déjà présents avant ce lot : bannières/carrousel dynamique, prédictions et VC, ligues privées/publiques et classements, duels, communautés VibeSquad, trophées et statistiques.

Fonctions V2 déployées sur les trois sites Cloudflare Pages le 18/12/2026 :

- Carte joueur exportée en PNG et partageable à la demande. Elle ne contient ni solde, ni identifiant de compte, ni ville.
- VibeQuiz : échelle de 15 questions vers 1 000 000 de points, minuteur tenu par le serveur, deux paliers, trois jokers, une partie par jour UTC. Classement au meilleur score de la semaine. Un peu d'XP, aucun VC ni achat.
- VibeWrapped des 365 derniers jours, fondé sur `my_stats`; le partage est textuel et n'inclut ni solde ni mises.
- Boutique cosmétique gratuite : cadres de profil déverrouillés avec l'XP, sans achat, monnaie ou avantage compétitif.
- Palmarès personnel : les rangs, points et divisions des saisons clôturées sont consultables depuis VibeRank.
- Tendances VibeRank anonymisées : pronostics agrégés uniquement des joueurs ayant activé le partage, avec un seuil minimal de 10 participants.

Ajouts V2 préparés dans le dépôt, en attente de publication :

- Divisions actives à huit niveaux (Rookie à Legend), avec promotion/rétrogradation indicative après au moins 100 joueurs éligibles. Les VC n'influencent pas le rang.
- Hall of Fame global des champions, réservé aux profils publics ayant activé le partage. Les filtres pays, continent, sport et club, ainsi que les records de précision, restent à construire.
- VibeAI MVP déterministe : comparaison des résultats passés provenant uniquement de fournisseurs approuvés et analyse personnelle VibeRank. Aucun modèle génératif, pronostic futur ni conseil de mise.

Fantasy et enrichissement de VibeLive restent bloqués tant qu'une source de statistiques joueurs, compositions et événements n'a pas des droits de redistribution adaptés. L'application n'invente aucune donnée.

Les migrations du VibeQuiz, de la boutique cosmétique et des tendances sont appliquées sur Supabase PredVibe en production (versions `20261218180000` à `20261218200000`).
Les migrations des divisions et VibeAI (`20261218210000` et `20261218220000`) sont validées localement, mais ne sont pas encore appliquées en production. Ne pas publier la nouvelle interface web avant leur application.

## Recette

| Critère | Où |
| --- | --- |
| AC01 à AC08, AC10, AC12 | `tools/acceptance.test.ts`, sur PostgreSQL |
| AC09, AC11 | `apps/mobile/test/app_test.dart` : coupure réseau, 19 écrans en 4 formats dont texte à 200 %, cibles tactiles, contraste |
| Lecteur d'écran réel, iOS, appareils physiques, charge, pentest | À faire |
