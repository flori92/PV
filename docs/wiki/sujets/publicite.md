# Publicité : allumée, régie maison

Mis à jour le 22/12/2026. **Allumée le 22/12** à la demande de l'utilisateur, avec une annonce maison « Votre marque ici » dans le panneau de droite (ordinateur), qui mène à https://predvibe.app/annonceurs/. Les pages Confidentialité (site et app) le disent.

## Ce qui existe
- Régie maison dans le back-office, onglet « Publicité » : annonceur, titre FR/EN, image, lien, emplacement, durée, fréquence, plafond d'affichages, compteurs.
- Quatre emplacements (`AdSlot`) : panneau de droite à côté du ticket (`sidebar`, ordinateur), accueil, page match (onglet Infos), tendances. Rien ne s'affiche tant que `ads_enabled` est à `false`.
- Seul un superadmin allume ou éteint.

## Ciblage (22/12)
Au back-office : pays, villes, sports, équipes et ligues (noms exacts). Vide = tout le monde ; la cible la plus précise passe d'abord.
- **Toujours** : le contexte de l'écran (`p_context` : sport, équipes du match, ligue ouverte) et le pays ou la ville déclarés. Pas de profilage.
- **Seulement avec l'accord du joueur** (`ad_consents`, désactivé par défaut, dans Réglages et dans « Pourquoi cette annonce ? ») : sports joués sur 90 jours, compétitions favorites, équipes suivies, ligues.
- « Pourquoi cette annonce ? » liste chaque critère retenu. Les annonceurs ne reçoivent aucune donnée.
- **Pas fait : suivi sur d'autres sites façon Meta.** Il faudrait une régie externe (Google Ad Manager, Meta Audience Network), un bandeau de consentement, des cookies tiers, et revoir la politique de confidentialité. La loi camerounaise de 2024 et le RGPD imposent un accord préalable. Leurs règles sur les jeux qui imitent le pari sont aussi à vérifier.

## Règles tenues par le serveur
- Ni pari, ni casino, ni argent réel : déclaration obligatoire, gardée dans l'audit.
- Aucune annonce pour un joueur en pause, ni près des pronostics ou d'un bulletin.
- Compteurs par jour, sans lien avec un joueur. Aucun ciblage.

## Avant d'allumer
1. Relire la page Confidentialité (site et app) : elle annonce aujourd'hui « pas de publicité ».
2. Vérifier la règle fiscale et le contrat avec l'annonceur.
3. Ne jamais accoler une annonce à la photo d'un joueur : cela laisserait croire qu'il soutient la marque.

## Plus tard : AdSense ou AdMob
Non branchés. Il faudra un compte, un écran de consentement, `ads.txt`, et ouvrir la règle de sécurité du site (CSP). À vérifier d'abord : leurs conditions pour les jeux qui imitent les paris, même gratuits.

## Toutes les annonces acceptées (22/12)
Décision du propriétaire : aucune catégorie refusée. Pour les paris et jeux d'argent (`ads.gambling`) : au moins un pays ciblé, licence de l'annonceur déclarée (audit), mention « 18+ · Jouer comporte des risques », jamais pendant une pause, masquables par chaque joueur (`ad_consents.hide_gambling`).
- Une annonce n'est créée qu'avec un vrai contrat : ne jamais afficher la marque d'un bookmaker sans son accord.
- **À vérifier avant la première annonce de paris** : loi de chaque pays ciblé ; règles de Google Play et de l'App Store sur la publicité pour les jeux d'argent dans une app qui imite le pari. Voir aussi la [règle zéro argent réel](../decisions/2026-12-17-zero-argent-reel.md), qui reste vraie pour le jeu lui-même.
