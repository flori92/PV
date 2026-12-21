# Photos des cartes de match

Mis à jour le 21/12/2026.

## Ordre d'affichage
- **Cartes** (`app.card_photo`, champ `photo` de `fixture_json`) : duel précis, photo envoyée à la main, stade ou salle, joueur à défaut de stade, sinon affiche du sport embarquée.
- **Page match** (`match_media`) : les photos du duel et du lieu se succèdent toutes les 7 secondes, un joueur de chaque club sur les côtés. Le joueur choisi change d'un match à l'autre.
- Mêmes fonds sur VibeRank, les défis et les tendances (`PhotoCard`). Le calendrier n'a **qu'une photo par championnat** : une journée peut compter des centaines de matchs, donc des dizaines de Mo.

## Le robot (fonction `media`, toutes les 2 minutes)
Aucune intervention. Deux équipes par passage, celles qui jouent sous 14 jours d'abord, chacune revue tous les 30 jours.
1. Wikidata donne le club, sa chaîne YouTube officielle et son effectif.
2. Wikipédia confirme : la **première phrase** de la page du joueur doit citer le club. Sans cela, des joueurs partis restaient (Marner à Toronto).
3. Commons donne le fichier : licence CC0, domaine public, CC BY ou CC BY-SA, auteur connu.
4. La copie va dans le dépôt public `banners/auto`. Les photos périmées sont remplacées et effacées ; **celles envoyées à la main ne bougent jamais**.

**Vidéos** : flux publics des chaînes officielles (ligues, puis clubs quand ils jouent), gardées 45 jours, titres de paris écartés. Elles se lisent dans l'app ([lecteur](videos-et-emissions.md)). Affichées sur l'accueil, « Découvrir » et l'onglet Infos du match.

Suivi dans le back-office, onglet « Médias » : on peut y couper une chaîne.

## Deux origines manuelles
- **Récolte du 21/12** : 309 équipes et 7 duels, vérifiés à l'œil, dans `apps/mobile/web/stades`.
- **Photos de l'utilisateur** : back-office, « Équipes » › Photos, ou « Matchs » › menu › Photos de ce duel. Crédit et attestation de droits obligatoires. Les photos d'agence passent uniquement par là.

## Crédits
La page « Sources et licences » lit `photo_credits()` : toujours à jour.

## Pièges
- Wikimedia limite les demandes groupées (429) : une équipe à la fois, une seconde entre deux appels, nouvel essai six heures plus tard.
- Les photos du robot ne sont pas relues par un humain : en cas d'erreur, supprimer la photo ou en envoyer une.
- Un « media center » posé le même jour par un autre assistant (migration `20261221153518`, fonction `media-desk`) est vide et sans tâche programmée. Sa liste de chaînes a été reprise ; il peut être retiré.
