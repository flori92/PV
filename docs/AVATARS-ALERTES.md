# Portraits et suivi des équipes

## Parcours joueur

- Accueil → Boutique ou Profil → Photo. Choisir l’un des neuf avatars gratuits, son initiale ou une photo de la galerie. La photo est centrée et convertie sur l’appareil en PNG carré de 224 px. L’enregistrement d’un autre choix remplace la photo. Le serveur réserve le portrait au titulaire du compte. Sur la carte, masquer le portrait remet l’initiale avant partage. Le cadre reste visible.
- Cadres → choisir le rendu → Enregistrer. Les quatre modèles illustrés demandent 250, 1 000, 2 500 et 5 000 XP. L’essai est libre, le serveur vérifie les droits sans débiter de points. Les treize images sont intégrées à Flutter.
- Profil → Mes équipes, ou cloche sur la fiche du match. Le calendrier Favoris affiche aussi les rencontres des équipes suivies. La cloche désactivée arrête le suivi de cette équipe. Un rappel reste possible si l’autre équipe, le match ou la compétition est également en favori.
- Réglages → Notifications pour activer séparément le rappel dans l’heure précédente, les compositions, les changements de score, les étapes du match et les actions. Consulter la cloche du compte pour relire les alertes. En football, ouvrir Direct & compos pour voir les titulaires, le banc et les actions disponibles.
- Pour les notifications système, activer « Alertes sur cet appareil » sur la version web HTTPS et accepter la permission du navigateur. Sur iPhone, utiliser Safari → Partager → Sur l’écran d’accueil et lancer PredVibe depuis son icône. Sur les applications natives Android et iOS, cette version fournit la boîte de notifications dans l’app. Elle ne contient pas de transport natif FCM/APNs.

## Installation

1. Partir de la base PredVibe avec les migrations précédentes. Appliquer la migration `player_looks_and_team_alerts` une seule fois avec le processus de migration du projet. Sur un projet Supabase déjà synchronisé, vérifier l’historique avant tout envoi pour éviter de rejouer les migrations existantes. Les tables privées sont dans le schéma app, avec RLS et sans accès direct client.
2. Vérifier les deux entrées Vault déjà utilisées par les autres tâches, `project_url` et `sync_secret` (32 caractères minimum), les extensions pg_cron et pg_net, ainsi que la tâche predvibe-tick. Garder les secrets hors de Flutter et de Git. La fonction utilise la clé serveur API_FOOTBALL_KEY existante.
3. Déployer `supabase functions deploy fan-live` depuis la racine. La fonction valide le secret par worker_authorize avant tout traitement. Installer ensuite [tools/install_fan_live.sql](../tools/install_fan_live.sql) depuis le SQL Editor. La première exécution génère les clés VAPID. Seule la clé publique est exposée au joueur.
4. Reconstruire puis publier l’application et la notice de confidentialité via le processus de déploiement existant. Pour une compilation locale depuis apps/mobile, utiliser `flutter pub get` puis `flutter build web --no-web-resources-cdn --dart-define-from-file=config/production.json`. Servir les fichiers fan-worker.js et fan-push.js à la racine HTTPS de l’application.
5. Vérifier sur deux comptes de test que le portrait est privé, que la cloche sur les deux clubs ne double pas le rappel, que le lien ouvre le bon match et que la déconnexion retire l’appareil des envois. Les tests automatisés emploient des abonnements simulés. Ne pas envoyer d’essai à un vrai public.

## Couverture et exploitation

Le rappel et les étapes générales suivent les rencontres disponibles dans PredVibe. Les sports à scores fréquents ont des alertes de score espacées. Les données football détaillées nécessitent un match lié dans app.fixture_links, une source API-Football autorisée par la configuration existante, une clé active et du quota. La synchronisation du calendrier crée les correspondances. Aucune composition n’est publiée sans deux onze complets. Les incidents antérieurs de plus de six minutes de jeu ne sont pas renvoyés lors du rattrapage.

Le job vérifie chaque minute si une exécution est utile. Il réutilise app.take_quota pour tous les abonnés. Avec un quota de 100 appels par jour, un seul match est interrogé par requête, au plus une fois toutes les 14 à 15 minutes par match. Le flux peut donc être partiel. Avec plus de 100 appels configurés, les requêtes regroupent au plus 20 matchs, environ toutes les minutes en direct et toutes les quatre minutes avant le début. Ne relever le plafond qu’après activation effective d’un forfait compatible. Aucun abonnement n’est acheté par le code.

Les notifications Web Push non lues sont éligibles pendant dix minutes avec trois essais au maximum. Le navigateur peut retarder ou refuser la livraison. Les abonnements expirés sont retirés. Vérifier le résultat des tâches predvibe-tick et predvibe-fan-live, ainsi que les réponses HTTP dans net._http_response sans afficher les en-têtes ni les clés. Pour suspendre les envois externes et les appels détaillés, exécuter `select cron.unschedule('predvibe-fan-live');`. La boîte de notifications et le calcul des rappels par predvibe-tick restent actifs.

## Recette locale

Utiliser exclusivement une base jetable pv_test pour le script reset_db.sh. Depuis tools, exécuter `npm test` puis `node --test desk.test.ts`. Depuis apps/mobile, exécuter `flutter analyze` puis `flutter test`. Les tests couvrent entre autres le recadrage, les styles verrouillés, les préférences, les compositions incomplètes, les doublons, le retrait des équipes et la fin de session.
