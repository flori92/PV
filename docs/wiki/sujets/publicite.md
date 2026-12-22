# Publicité : allumée, régie maison

Mis à jour le 22/12/2026. **Allumée le 22/12** à la demande de l'utilisateur, avec une annonce maison « Votre marque ici » dans le panneau de droite (ordinateur), qui mène à https://predvibe.app/annonceurs/. Les pages Confidentialité (site et app) le disent.

## Ce qui existe
- Régie maison dans le back-office, onglet « Publicité » : annonceur, titre FR/EN, image, lien, emplacement, durée, fréquence, plafond d'affichages, compteurs.
- Quatre emplacements (`AdSlot`) : panneau de droite à côté du ticket (`sidebar`, ordinateur), accueil, page match (onglet Infos), tendances. Rien ne s'affiche tant que `ads_enabled` est à `false`.
- Seul un superadmin allume ou éteint.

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

## Demande refusée le 22/12 : publicités Winamax, Betclic
Refusé : contraire à la [règle zéro argent réel](../decisions/2026-12-17-zero-argent-reel.md), publicité pour les paris très encadrée (en France, opérateurs agréés seulement), risque pour Google Play et l'App Store, et une annonce sous la marque d'un tiers sans contrat serait fausse. Changer cette règle est une décision du propriétaire, à prendre avec un avis juridique, pays par pays.
