---
maj: 2026-12-19
sources: [apps/mobile/android/app/build.gradle.kts, docs/EXPLOITATION.md]
---
# Livraison Android

- La compilation `--release` exige `android/key.properties` (ignoré par git) pointant vers la clé de publication, rangée hors du dépôt dans le dossier personnel de l'utilisateur. Sans elle, la compilation s'arrête volontairement.
- La clé et son mot de passe sont tenus par l'utilisateur seul ; l'agent ne les lit ni ne les saisit.
- Piège du 19/12 : `android:debuggable` codé en dur dans le manifeste de publication bloquait la compilation (contrôle lint) ; retiré.
- Fichiers produits dans `livrables/` : `PredVibe.apk`, `PredVibe.aab`, `PredVibe-demo.apk`.
- Google Play : reporté ([décision](../decisions/2026-12-19-pwa-avant-stores.md)). À la première mise en ligne, garder la signature d'application par Google Play.
