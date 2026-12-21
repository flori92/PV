# Sources de données

Essais réalisés les 17 et 18 décembre 2026 par appels directs.

Budget initial gratuit. Voir le [plan à 100 € par mois](JOURNAL-17.md) pour les options de production. Chaque source a un statut, modifiable par le superadmin avec motif journalisé.

| Source | Statut | Clé | Rôle | Vérification |
| --- | --- | --- | --- | --- |
| TheSportsDB | En test | Partagée | Autres sports, Süper Lig et Pro League | Essayée : 9 sports et championnats lus, scores à jour. Abonnement demandé pour une app en store |
| OpenLigaDB | Approuvée (ODbL) | Aucune | Direct de la Bundesliga, second avis | Essayée sur la journée 13 |
| football-data.org | En test | Configurée | Calendriers et résultats de 9 compétitions depuis le 17/12/2026, scores différés | Essayée en production |
| API-Football | En test | Configurée | Direct toutes les 5 minutes, 100 appels par jour, rapprochement la veille | Essayée en production : 7 matchs du 18/12 reliés sur 7. Suivi d'un match réel encore à observer |
| Sportmonks | En test | Gratuite, à créer | Direct Écosse et Danemark | Non testée, faute de clé |
| SportsDataverse Data | En test (CC BY 4.0) | Aucune | Calendrier et résultats NCAA FBS; import historique de la saison précédente | Vérifié le 18/12/2026 : release mise à jour le 17/12, 808 résultats historiques et 3 matchs programmés le 19/12 |
| OpenFootball | Écartée | - | Historique | Aucun score après le 20 septembre 2026 |

| API-Sports (basketball, handball, hockey, rugby, volley, NFL, baseball) | Bloquée | Même clé qu'API-Football | En pause depuis le 19/12/2026 : compte suspendu | Ne pas réactiver sans IP dédiée |
| SportsDataverse NBA/NHL | En test | Aucune | Complète les calendriers NBA et NHL, plafonnés à 3 matchs par jour sur TheSportsDB gratuit | Vérifié le 21/12/2026 : +110 matchs NBA et +99 NHL au premier passage |
| nflverse | En test | Aucune | Scores finaux NFL, CC BY 4.0 | Fichier du 21/12/2026, 272 matchs 2026 |

| TheSportsDB livescore et recherche | En test | Clé partagée | Direct multi-sports, fiches et recherche d'un résultat en retard | Vérifié le 21/12/2026 : livescore gratuit complet ; recherche `searchevents` a clos les matchs NBA de la nuit |

### Comment les sources se combinent

1. La source principale d'un championnat porte le calendrier et l'historique de la saison : football-data.org pour 10 compétitions de football, TheSportsDB pour le reste.
2. Depuis la pause API-Sports, SportsDataverse complète NBA et NHL, nflverse la NFL, OpenLigaDB la DEL, et TheSportsDB fournit le livescore, les fiches et la recherche des résultats en retard. `app.league_links` relie ces identifiants aux nôtres. Un score encore absent chez la source n'est pas inventé.
3. Un match déjà connu est relié. Un match absent est ajouté si les deux équipes sont reconnues sans ambiguïté. Si la source principale le publie ensuite, elle l'adopte : jamais de doublon.
4. Deux scores finaux différents suspendent le règlement.

**Avant publication.** Couper les sources en test arrête TheSportsDB et API-Sports tant qu'elles ne sont pas approuvées. API-Sports et football-data.org sont gratuites : il faut vérifier leurs conditions, puis les passer en « Approuvée ». TheSportsDB demande un abonnement pour une app en store : sans elle, les championnats hors football n'ont plus d'historique et leurs multiplicateurs n'apparaissent qu'après 5 matchs suivis par équipe.

## Direct

- Interrogé uniquement pendant les matchs. Quota : ralenti à 80 %, réservé aux résultats à 90 %, arrêté à 100 %.
- « En direct » s'affiche seulement si la donnée a moins de 3 minutes. Sinon « Score différé » avec l'heure, ou « Direct indisponible ».
- Un score en direct ne règle jamais un ticket. Les deux valeurs doivent être des entiers de 0 à 300. Une paire incomplète ou invalide est transmise comme inconnue. Un vrai 0–0 reste affichable.
- Le mobile vérifie aussi l’âge du relevé en cache. Une date absente, future ou vieille d’au moins trois minutes désactive la mention « En direct ».
- À minuit UTC, si deux dates attendent des résultats, le connecteur API-Football alterne entre elles à raison d’un appel toutes les 30 minutes au maximum.
- Un match n'est rapproché entre deux sources que si l'heure et les deux clubs concordent sans ambiguïté.
- Deux scores finaux différents suspendent le règlement et ouvrent une demande de validation.

## Championnats actifs

| Sport | Championnats |
| --- | --- |
| Football (13) | Premier League, Championship, La Liga, Serie A, Bundesliga, Ligue 1, Primeira Liga, Eredivisie, Brasileirão (saison 2027), Champions League, Süper Lig, Pro League belge, Saudi Pro League |
| Basketball (7) | NBA, EuroLeague, Liga ACB, Betclic Élite, Lega Basket, BBL, Basketbol Süper Ligi |
| Hockey (5) | NHL, SHL, National League, DEL, Ligue Magnus |
| Handball (3) | Bundesliga, Starligue, Liga ASOBAL |
| Volley-ball (3) | SuperLega, PlusLiga, Ligue A |
| Rugby (2) | Top 14, Premiership |
| Football américain (2) | NFL, NCAA Football FBS |

La MLB est enregistrée, désactivée jusqu'au printemps. Tout se gère dans le back-office, onglet Championnats.

Lecture par date : la clé gratuite ne renvoie que 3 matchs par jour et par championnat. API-Sports comble ce manque pour la veille, le jour et le lendemain ; au-delà, le calendrier NBA et NHL reste partiel.

Le tennis reste sans flux gratuit vérifié pour un usage en production : le miroir Sackmann trouvé annonce CC BY-NC-SA 4.0, et un autre dépôt ne fournit qu'un échantillon de 30 jours sans licence claire. Ces archives ne sont pas importées. Cricsheet peut servir à l'historique du cricket, mais ses conditions de redistribution dans l'app doivent être confirmées. La F1 et les cartes MMA demandent en plus des modèles de compétition spécifiques; aucune source gratuite complète n'est activée.

## Clé TheSportsDB

La clé partagée `123` sert aux essais. Elle répond `HTTP 429` après une dizaine d'appels rapprochés. Pour une app publiée, prendre une clé personnelle sur thesportsdb.com et vérifier ses conditions d'usage.

## Fraîcheur

| Situation de la journée | Intervalle |
| --- | --- |
| Match en cours | 2 min |
| Résultat attendu depuis plus de 4 h | 1 h |
| Match dans les 10 jours | 6 h |
| Journée terminée depuis moins de 4 jours | 24 h |
| Reste de la saison | 10 jours |

Pour TheSportsDB, les résultats après prolongation ou tirs au but ne déclenchent pas de règlement automatique en football, rugby et handball. Une autre source peut fournir le score du temps réglementaire. Les marchés à deux issues des autres sports incluent les prolongations.

## Multiplicateurs

Calcul interne, dans `app.compute_odds`. 20 derniers matchs terminés de chaque équipe dans la compétition, toutes saisons confondues sur 540 jours, pondérés exponentiellement (durée caractéristique d'un an); référence du championnat pondérée sur la même période et régularisation de 4 matchs. Multiplicateur = 1 / probabilité, arrondi à deux décimales, plafonné à 8,00 ; une issue sous 1,10 n'est pas proposée. Aucun marché si une équipe a moins de 5 matchs observés. Chaque version publiée est immuable et le ticket garde la sienne.

| Sport | Modèle | Marchés |
| --- | --- | --- |
| Football | Poisson | 1N2, double chance, buts, les deux marquent, score exact |
| Rugby, handball | Loi normale | 1N2, écart, total |
| Basketball, hockey, volley, football américain, baseball | Loi normale | Vainqueur prolongation comprise, écart, total |

Les écarts-types par sport (`app.sports`) sont des valeurs de départ choisies par ordre de grandeur, pas ajustées sur des données. À calibrer avant la bêta, comme le plafond de 8,00 qui rend les issues rares moins généreuses que leur probabilité.

VibeRank reste réservé au football : le score exact n'a pas de sens au basketball.
