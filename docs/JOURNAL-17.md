# PredVibe · journal et 17 sports

## Catalogue et données

Les 10 premiers sports sont prioritaires. Le sélecteur commun de l’accueil et du calendrier respecte cet ordre. Les 5 nouvelles disciplines hors du modèle de duel sont consultables dans des agendas distincts. Aucune cote ni aucun règlement n’est créé à partir de ces agendas.

| Ordre | Discipline | Flux prévu | Usage |
|---|---|---|---|
| 1 | Football | football-data.org, API-Football, OpenLigaDB | Calendrier et direct, quotas en base |
| 2 | Basketball | API-Basketball, TheSportsDB | Calendrier et direct |
| 3 | Tennis | Live Tennis API | Matchs, sets et jeux en cours, programme |
| 4 | Cricket | TheSportsDB | Big Bash League en base et agenda IPL 4460 |
| 5 | Formule 1 et sports mécaniques | TheSportsDB 4370 et 4407, API-Formula-1 | Grands Prix et MotoGP |
| 6 | MMA et UFC | TheSportsDB 4443, API-MMA | UFC et combats des sept jours à venir |
| 7 | Boxe | TheSportsDB 4445 | Programme |
| 8 | Rugby | API-Rugby et TheSportsDB | Calendrier et résultats |
| 9 | Football américain | API-NFL et TheSportsDB | NFL |
| 10 | Baseball | API-Baseball et TheSportsDB | MLB, selon saison |
| 11 | Athlétisme | TheSportsDB 5282 | Diamond League |
| 12 | Cyclisme | TheSportsDB 4465 | UCI World Tour |
| 13 | Handball | API-Handball et TheSportsDB | Calendrier et résultats |
| 14 | Volleyball | API-Volleyball et TheSportsDB | Calendrier et résultats |
| 15 | Hockey sur glace | API-Hockey et TheSportsDB | Calendrier et résultats |
| 16 | Golf | TheSportsDB 4425 | PGA Tour |
| 17 | E-sport | PandaScore | Agenda uniquement, sous réserve d’accord pour cet usage |

Les codes historiques fighting, hockey et nfl sont conservés. Le script [scope17.sql](../tools/scope17.sql) désactive huit compétitions sans supprimer les rencontres. Lancer ce script après les migrations sur une nouvelle instance. Le retirer du déploiement ne réactive pas ces compétitions. Pour les restaurer, réactiver uniquement les identifiants retournés par le script. Les quinze premiers jours d’un nouveau flux doivent être suivis pour mesurer sa couverture.

## Budget indicatif mensuel

| Poste | Provision USD |
|---|---:|
| [API-Football Pro](https://www.api-football.com/pricing) | 16 |
| [API-Basketball Pro](https://api-sports.io/sports/basketball) | 13 |
| [TheSportsDB Small Business](https://www.thesportsdb.com/pricing) | 20 |
| [Live Tennis Basic](https://livetennisapi.com/pricing) | 9,99 |
| [Perplexity Search](https://docs.perplexity.ai/docs/getting-started/pricing) et [Gemini](https://ai.google.dev/gemini-api/docs/models/gemini-3.1-flash-lite) | 5 |
| Supabase, provision selon la documentation du dépôt | 10 |
| Total estimé | 73,99 |

Hypothèses de simulation de 1 € par dollar et 20 % de taxes, soit 88,79 € et une marge de 11,21 €. Revoir devis, devise du basket, taxes, frais de change, hébergement réel, quotas et droits d’affichage avant tout achat. Remplacer les hypothèses dans la commande ci-dessous. Le script sort en erreur au-delà de 100 €. Il ne bloque pas une facture externe. Fixer les plafonds et couper la recharge automatique côté fournisseurs. Les droits de reproduction des images, les licences de presse, les droits sur les données et le cas des jeux de pronostics demandent une vérification distincte. [PandaScore](https://www.pandascore.co/pricing) reste facultatif. Ne pas l’activer sans confirmation de l’éligibilité de PredVibe.

```sh
EUR_PER_USD=1 TAX_PERCENT=20 SUPABASE_USD=10 EXTRA_EUR=0 node tools/budget.mjs
node --test tools/connectors.test.ts tools/desk.test.ts
```

## Activation

1. Vérifier les secrets Vault project_url et sync_secret du projet. Déployer les fonctions avec les options de supabase/config.toml. Créer le bucket privé predvibe-desk, type application/json, taille maximale 512 Kio. Un POST authentifié avec le secret de synchronisation et le corps {"action":"init"} assure aussi sa création. Ne jamais donner de droit client d’écriture sur ce bucket.
2. Exécuter [install_desk.sql](../tools/install_desk.sql) dans l’éditeur SQL. L’appel toutes les cinq minutes vérifie le secret par worker_authorize. Seuls list, article et sport sont publics. Les lectures ne sollicitent aucun fournisseur de données.
3. Recompiler l'app web et les APK avec `--dart-define=PV_DESK=true` : sans ce réglage, le journal, les liens d'agenda et les cinq disciplines informatives restent masqués, pour qu'aucun joueur ne tombe sur un service inactif.
4. Configurer les secrets Edge dans Supabase. Garder les clés hors du dépôt, de Flutter et des notebooks. PV_EXTRA_SPORTS est une liste séparée par des virgules. Les flux sont désactivés par défaut. Activer uniquement ceux couverts par contrat.

| Secret | Flux ou effet |
|---|---|
| SPORTSDB_KEY | boxing, athletics, cycling, golf, cricket, motorsport, ufc. Clé V2 dédiée, maximum 32 requêtes par jour supplémentaires |
| API_FOOTBALL_KEY | formula1 et mma, respectivement au plus 8 et 28 appels par jour, sous réserve de couverture de la saison |
| LIVE_TENNIS_KEY | tennis, 2 appels par passage, 576 par jour. Basic requis pour cette cadence |
| PANDASCORE_TOKEN | esports, programme toutes les 30 minutes |
| PV_EXTRA_SPORTS | Exemple après validation des licences → tennis,cricket,motorsport,formula1,ufc,mma,boxing,athletics,cycling,golf,esports |
| PV_NEWS | on pour publier, off pour arrêter |
| PERPLEXITY_API_KEY et GEMINI_API_KEY | Recherche et rédaction |
| PV_PRO_FEEDS | api-football,api-basketball uniquement si abonnés. Le worker sync conserve son contrôle worker_quota |

Après confirmation de chaque abonnement Pro, relever séparément la limite dans app.providers pour le code concerné. Exemple pour le football uniquement, à exécuter manuellement après confirmation de 7 500 requêtes par jour.

```sql
update app.providers set daily_quota=7500 where code='api-football' and daily_quota=100;
```

Un retour au gratuit implique de retirer le code de PV_PRO_FEEDS et de restaurer la limite à 100. Les appels live passent alors de la minute aux fréquences initiales. Aucun surclassement n'est automatique. Les autres flux conservent leurs quotas d’origine. Un relevé peut être incomplet ou retardé. Le tennis masque les matchs en cours après sept minutes sans relevé. Chaque programme est un instantané limité à 100 événements, sans historique complet ni garantie de disponibilité.

## Journal

À 07 h et 18 h de Douala, le serveur recherche les nouvelles sur dix domaines de presse présélectionnés dont Reuters, AP, BBC, ESPN, The Guardian, Le Monde, France 24 et RFI. Le filtre de recherche porte sur la journée écoulée. Les dates sans heure sont évaluées à minuit UTC, ce qui peut écarter des contenus récents. Le soir, le système exclut les liens déjà utilisés le matin et demande un angle complémentaire, notamment africain. Aucun accès aux paywalls ni stockage des extraits de travail. Utiliser uniquement des sources dont les conditions permettent cet usage.

Gemini 3.1 Flash-Lite rédige en français. Une seconde passe du même modèle vérifie les faits sur les extraits. Ces vérifications peuvent manquer une erreur. Relire les premières éditions et retirer immédiatement tout objet erroné du dossier published. Pour suspendre les publications, passer PV_NEWS à off. Un objet est créé par édition. Chaque plage de vingt minutes possède un verrou de création unique, soit trois tentatives au maximum par édition et 186 sur 31 jours. Si les contrôles ne passent pas, l’édition peut manquer. Une alerte d’exploitation est à prévoir en l’absence du fichier à 08 h ou 19 h.

Le contrôle impose trois à six sujets, deux sports et deux médias minimum, 600 mots maximum. Les liens sont reconstruits côté serveur. Les 28 dernières éditions sont listées. Les liens directs restent valides tant que le fichier publié existe. En natif, définir PV_APP_URL à la compilation pour changer le domaine de partage. Le web utilise son origine courante.

### Vérification et arrêt

```sql
select jobname,active,schedule from cron.job where jobname='predvibe-desk';
select name,created_at from storage.objects where bucket_id='predvibe-desk' and name like 'published/%' order by created_at desc limit 10;
-- Arrêt de tous les appels du journal et des agendas
-- select cron.unschedule('predvibe-desk');
```

Contrôler aussi les logs Edge et les réponses HTTP de pg_net. Un cron réussi prouve uniquement la mise en file. Les quotas de recherche et de génération sont indépendants des API sportives. Les deux appels Gemini sont plafonnés à 2 400 puis 500 jetons de sortie. Adapter la provision de 5 USD après les premiers relevés et couper le service avant dépassement.

### Colab et Kaggle

Importer [le notebook](../notebooks/PredVibe-Gemma.ipynb) dans [Colab](https://colab.research.google.com/) pour une itération rapide ou dans un [notebook Kaggle privé](https://www.kaggle.com/code) pour versionner les expériences. Il compare deux consignes sur 17 cas synthétiques. Le modèle expérimental Gemma 3 1B n’est relié à aucune publication. Les quotas et interruptions de session rendent ces environnements inadaptés au service permanent.
