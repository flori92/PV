# Photos des cartes de match

Mis à jour le 21/12/2026.

## Ordre d'affichage
`app.card_photo` choisit une photo par match, et `app.fixture_json` la transmet dans `photo` :
1. une photo du **duel** précis, à l'aller comme au retour ;
2. une photo **envoyée à la main** pour le club qui reçoit (joueur, stade) ;
3. la photo libre de son **stade ou de sa salle** ;
4. sinon, l'affiche du sport embarquée dans l'app (`core/posters.dart`).

## Deux origines
- **Récolte libre** : Wikidata donne le stade du club, Wikimedia Commons la photo. Licences gardées : CC0, domaine public, CC BY, CC BY-SA. Fichiers dans `apps/mobile/web/stades`, servis par notre site (rien n'alourdit l'APK, aucun appel des joueurs vers Wikimedia). Liste : migration `20261221151000_stadium_photos.sql`.
- **Photos de l'utilisateur** : back-office, « Équipes » › Photos, ou « Matchs » › menu › Photos de ce duel. Crédit et attestation de droits obligatoires, gardés dans l'audit (`card_photo.add`). Les photos d'agence passent uniquement par là : on ne les copie jamais depuis un site.

## Crédits
La page « Sources et licences » lit `photo_credits()` : elle est toujours à jour. Retirer une photo la retire aussi des crédits.

## Pièges
- Wikimedia limite fortement les demandes groupées : une seule file, et chercher les clubs par leur nom exact. Les questions par pays ou par ligue dépassent le délai.
- Regarder chaque photo : parkings, passants et stades en travaux passent les filtres automatiques.
- Un club change de stade : corriger dans le back-office en envoyant une photo, elle passe devant.
