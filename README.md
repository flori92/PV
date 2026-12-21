# PredVibe

Jeu social gratuit de pronostics sportifs, réservé aux adultes. Jetons virtuels sans valeur, aucun paiement. Application Flutter (Android, iOS, web) reliée à un serveur Supabase qui détient seul les règles, les soldes et les classements.

[Guide des portraits, de la boutique et des alertes équipes](docs/AVATARS-ALERTES.md)

## Utiliser

App en production : https://app.predvibe.app. Back-office : https://admin.predvibe.app. APK relié au serveur : `livrables/PredVibe.apk` (hors dépôt).

Sans les réglages de `config/production.json`, l'app se compile en mode démonstration, avec des clubs fictifs et sans serveur. Ce mode sert aux tests automatiques et n'est plus distribué.

## Contenu

| Dossier | Rôle |
| --- | --- |
| `apps/mobile/lib` | App joueur. `core` : API, état, thème, textes FR/EN. `features` : un fichier par domaine |
| `apps/mobile/lib/admin` | Back-office Flutter web, compilé à part, absent de l'app joueur |
| `supabase/migrations` | Tables, moteur de jeu, API, administration, tâches planifiées |
| `supabase/functions/sync` | Calendriers, résultats, suivi en direct et gestion des quotas des sept connecteurs |
| `tools` | Serveur local de développement et recette automatisée du serveur |
| `docs` | Mise en production, exploitation, sources de données, écarts avec le cahier |

## Développer

Prérequis : Flutter 3.50+, Node 24+, PostgreSQL 16+. Docker n'est pas nécessaire.

```sh
cd tools && npm install && cd ..
export PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres
bash tools/reset_db.sh pv_dev
cd tools && DATABASE_URL=postgres://postgres@127.0.0.1:5432/pv_dev npm run dev
```

```sh
cd apps/mobile
# Émulateur Android : 10.0.2.2 désigne le PC
flutter run --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_KEY=dev
# Sans ces deux variables, l'app démarre en démonstration
flutter run
```

## Vérifier

Pour tester les connecteurs sans base de données, clé API ou accès réseau, lancer `node --test tools/connectors.test.ts` depuis la racine. Les réponses HTTP et les appels au serveur sont simulés.

La recette complète utilise une base locale jetable. La commande de réinitialisation recrée `pv_test` et efface son contenu.

```sh
bash tools/reset_db.sh pv_test && cd tools && DATABASE_URL=postgres://postgres@127.0.0.1:5432/pv_test npm test
cd apps/mobile && flutter analyze && flutter test
```

Mise en production : [docs/EXPLOITATION.md](docs/EXPLOITATION.md). Données sportives : [docs/SOURCES.md](docs/SOURCES.md). Écarts avec le cahier des charges : [docs/PERIMETRE.md](docs/PERIMETRE.md).

## Journal et couverture multisport

[Activer les 17 disciplines, le journal et les quotas](docs/JOURNAL-17.md) · [Comparer les consignes avec Gemma sur Colab ou Kaggle](notebooks/PredVibe-Gemma.ipynb)
