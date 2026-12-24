# Journal

## [2026-12-19] ingestion | Amorçage du wiki depuis le dépôt et les sessions du 17 au 19 décembre
Pages créées : projet, glossaire, cinq sujets, quatre décisions. Sources : README, docs/*.md, historique git jusqu'à c717e43.

## [2026-12-19] livraison | V2 : défis, salon de match, clubs, VibeNation, VibeAwards, VibeAcademy
Migration 20261219120000 appliquée en production, commit b313f6f. Voir [modes-de-jeu](sujets/modes-de-jeu.md).

## [2026-12-19] livraison | PWA installable et préparation du domaine
Bouton « Installer l'app », adresses predvibe.eu.org rattachées aux sites (commit afa3a64). Voir [hebergement-domaine](sujets/hebergement-domaine.md).

## [2026-12-19] livraison | Clé de publication Android et fichiers signés
Clé créée par l'utilisateur hors du dépôt ; APK, AAB et démo signés (commit c717e43). Voir [livraison-android](sujets/livraison-android.md).

## [2026-12-19] décision | Google Play reporté, la PWA suffit
Voir [la décision](decisions/2026-12-19-pwa-avant-stores.md).

## [2026-12-21] revue | Branche Codex « journal et 17 sports » relue, améliorée, fusionnée, supprimée
Deux tests corrigés. Le journal et les agendas sont masqués tant que PV_DESK n'est pas activé, et le sélecteur se limite aux sports du serveur. Fusion 4a48836. Voir [journal-agendas](sujets/journal-agendas.md).

## [2026-12-21] livraison | Catalogue aligné et web republié
Les huit sports retirés n'avaient déjà plus de compétition active en production, donc aucun changement en base. Web republié depuis main (4a48836 et suivants).

## [2026-12-21] revue | Audit de sécurité et durcissement du web
Supabase sain. HSTS et CSP stricte ajoutés, testés sur une prévisualisation puis mis en ligne (commit 1c163d9). Voir [securite](sujets/securite.md).

## [2026-12-21] question | Domaine à moins de 10 € chez Cloudflare
Disponibles au 21/12 (1re année / renouvellement, USD) : predvibe.app 8,20/14,20 · predvibe.dev 8,20/12,20 · predvibe.org 8,50/11,20 · predvibe.com 11,17/11,17 · .online/.site/.fun 4,99 puis 27,70 à 30,20. Achat à faire par l'utilisateur (coordonnées du titulaire), puis `bash tools/domain_activate.sh <réception> <domaine>`.

## [2026-12-21] livraison | predvibe.app en service
Sous-domaines, transfert d'e-mails, zone durcie, Supabase et modèles d'e-mails basculés ; sites republiés. Voir [hebergement-domaine](sujets/hebergement-domaine.md).

## [2026-12-21] livraison | predvibe.app authentifié chez Brevo
DKIM, SPF et DMARC créés dans Cloudflare, domaine vérifié, expéditeur noreply@predvibe.app actif. Voir [hebergement-domaine](sujets/hebergement-domaine.md).

## [2026-12-21] livraison | Expéditeur noreply@predvibe.app en service
Sender email changé dans Supabase ; e-mail de test délivré par Brevo depuis noreply@predvibe.app à 9 h 52. État de la protection des comptes noté dans [securite](sujets/securite.md).

## [2026-12-21] livraison | Captcha Turnstile, pare-feu et inspection réseau
Captcha intégré, pas encore exigé par Supabase. Pare-feu et limite de débit actifs sur predvibe.app. Voir [securite](sujets/securite.md).

## [2026-12-21] livraison | Page « Découvrir » et raccourcis sur l'accueil
La boutique et une dizaine de pages étaient introuvables. Voir [modes-de-jeu](sujets/modes-de-jeu.md).

## [2026-12-21] décision | Sources API-Sports mises en pause
Compte suspendu par le fournisseur depuis le 19/12. Voir [sources-donnees](sujets/sources-donnees.md).

## [2026-12-21] livraison | Tout passe en production, fin de la démo
Fusion des avatars et alertes d'équipes, migration NCAA oubliée appliquée (833 matchs), fonction `sync` redéployée, sites et fichiers Android refaits. 80 tests serveur et 43 tests d'interface. Voir [architecture](sujets/architecture.md).

## [2026-12-21] livraison | Relais de données et de direct sans API-Sports
TheSportsDB livescore, SportsDataverse NBA/NHL et nflverse branchés en production. NBA 257 → 367 matchs, NHL 287 → 386, résultats de la nuit NBA clos. Handball et Süper Lig restent sans score chez la source. Voir [sources-donnees](sujets/sources-donnees.md).

## [2026-12-21] livraison | Vraies photos sur les cartes de match
Stades et salles réels derrière les affiches, écussons face à face, dernier duel. Le back-office reçoit les photos de joueurs et de confrontations fournies par l'utilisateur, qui déclare en détenir les droits. Voir [photos-cartes](sujets/photos-cartes.md).

## [2026-12-21] livraison | Images et vidéos automatiques, publicité prête
Un robot trouve seul stades, joueurs actuels et vidéos officielles. Photos étendues à la page match, VibeRank, défis et tendances. Régie publicitaire complète, éteinte. Le « media center » d'un autre assistant, vide, a été repris. Voir [photos-cartes](sujets/photos-cartes.md) et [publicite](sujets/publicite.md).

## [2026-12-21] livraison | Lecteur vidéo intégré et émissions en direct
Les vidéos se lisent dans PredVibe. Une émission YouTube ou TikTok se programme au back-office et s'affiche seule en tête de l'accueil. Voir [videos-et-emissions](sujets/videos-et-emissions.md).

## [2026-12-21] bug | Carrousels bloqués à la souris
Flutter web n'accepte par défaut que le doigt pour faire glisser une liste. `DragScroll` (`core/widgets.dart`) l'ouvre à la souris dans toute l'app ; flèches ajoutées au rail de vidéos sur grand écran.

## [2026-12-21] livraison | Vidéos du jour : résumés, buts, émissions
Rubriques automatiques renouvelées toute la journée, 22 chaînes ajoutées, vidéos reliées à leur match. Voir [videos-et-emissions](sujets/videos-et-emissions.md).

## [2026-12-21] décision | Pas de contournement des vidéos réservées à YouTube
Les vidéos lisibles dans l'app passent d'abord ; les autres s'ouvrent dans une fenêtre intégrée sur mobile. Voir [videos-et-emissions](sujets/videos-et-emissions.md).

## [2026-12-21] bug | VibeWrapped mélangeait scores classés et tickets
« 1 score, 100 % » en haut, « 5 joués » en bas : deux comptages différents sans légende. `my_stats` renvoie maintenant `all` (tous les pronostics réglés) ; `sports` et `markets` ne comptent que les choix de tickets, et l'app le dit.

## [2026-12-21] décision | Combiné : une seule erreur rend une partie des jetons
50 % sur 5 matchs, 40 % sur 4, 25 % sur 3. Aide « C'est quoi un multiplicateur ? » ajoutée. Voir [la décision](decisions/2026-12-21-combine-une-erreur.md).

## [2026-12-22] décision | Interface sobre : plus de violet, affiche du jour fixe
Palette : noir, vert citron (marque) et ardoise (`slate`) ; le violet est retiré du thème, des bandeaux, de « Ma division » et des notifications (le cadre « Violet » de la boutique reste, c'est un choix du joueur). Écussons de l'affiche du jour : une seule apparition, plus de boucle ni de halo ; filet aux couleurs du club. Portrait de joueur sur le bord droit, 260 px au plus.

## [2026-12-22] livraison | Publicité allumée, VibeWrapped dans l'en-tête
Emplacement à droite du ticket ouvert avec une annonce maison ; page « Annoncer sur PredVibe » sur le site. Annonces de bookmakers refusées. Voir [publicite](sujets/publicite.md).

## [2026-12-22] livraison | Annonces ciblées par lieu, contexte et habitudes
Pays, ville, sport, équipe, ligue. Habitudes seulement avec l'accord du joueur (désactivé par défaut). Emplacement « Page d'une ligue » ajouté. Voir [publicite](sujets/publicite.md).

## [2026-12-22] décision | Toutes les annonces acceptées, paris encadrés
Fin du refus des annonces de paris, à la demande du propriétaire. Protections gardées : pays agréés, 18+, rien en pause, masquables. Voir [publicite](sujets/publicite.md).

## [2026-12-22] livraison | PWA plus rapide sur mobile
Cache de l'app, WebAssembly, écran de démarrage, données connues affichées d'abord, polices réduites. Voir [vitesse-pwa](sujets/vitesse-pwa.md).

## [2026-12-22] livraison | VibeQuiz en échelle, avec minuteur et jokers
Quinze questions vers 1 000 000 de points, paliers, une partie par jour, temps tenu par le serveur. Voir [modes-de-jeu](sujets/modes-de-jeu.md).

## [2026-12-22] livraison | En-tête allégé
Dans l’app, symbole seul (`HomeLogo`), qui ramène à l’accueil ; nom complet gardé sur l’entrée et la connexion. Sur téléphone, « Installer l’app » passe dans les raccourcis de l’accueil pour laisser le solde lisible. Ne pas resserrer les icônes sous 48 px (test AC11).

## [2026-12-23] livraison | Journal illustré, matin et soir
Articles et brèves écrits par une IA à partir des flux publics de la presse, vérifiés puis publiés sans intervention. La toute première édition a révélé un article sans chapeau qui faisait planter la page : corrigé des deux côtés. Voir [journal-agendas](sujets/journal-agendas.md).

## [2026-12-24] bug | Journal : une brève inventée à partir d'une amorce coupée
L'édition du 24/12 au matin annonçait à tort le passage de Pierre Gasly en Formule E : le flux de Motorsport ne donne qu'une amorce (« … Continuez de lire ») et l'IA a écrit la suite. Édition corrigée à la main le jour même (brève retirée, six textes repris). Dans `engine.ts` : `whole()` retire la phrase coupée et la formule de fin, les amorces d'articles payants sont écartées, et le vérificateur relit désormais un texte par appel.

## [2026-12-24] livraison | Alertes limitées à ses matchs, direct enrichi, alerte du journal
Les compétitions favorites envoyaient 77 rappels en trois jours à trois joueurs. Désormais : favoris, équipes suivies et tickets. Domination et statistiques dans « Direct & compos », une alerte par édition du journal. À vérifier pendant un vrai match de football : ce que TheSportsDB remplit en direct. Voir [AVATARS-ALERTES](../AVATARS-ALERTES.md).
