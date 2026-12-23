---
maj: 2026-12-23
sources: [docs/JOURNAL-17.md, supabase/functions/vibe-desk, commit 4a48836]
---
# Journal PredVibe AI et agendas des 17 disciplines

Le journal est **en service depuis le 23/12**. Les flux payants des agendas restent non souscrits.

- **Journal** : deux éditions par jour (7 h et 18 h, heure de Douala), avec une une, jusqu'à six articles, huit brèves illustrées et les scores de la base. Sources : flux RSS publics d'une quinzaine de médias. Rédaction gratuite par `gpt-oss-120b` sur Cloudflare Workers AI. Fonctionnement et arrêt (`PV_NEWS=off`) : [JOURNAL-17](../../JOURNAL-17.md#journal).
- **Pièges** : sans `reasoning_effort: low` ni réponse en flux, le modèle dépasse le délai. Les médias qui diffusent le texte complet dans leur flux (Afrik-Foot, Basket USA, HandNews) font les meilleurs articles ; un extrait de deux lignes pousse l'IA à inventer. Les photos de presse sont protégées : seules les photos libres sont reprises.
- **Agendas** : F1 et sports mécaniques, boxe, athlétisme, cyclisme et golf en consultation seule ; aucun marché ni règlement n'en découle.
- **Catalogue resserré à 17 disciplines** : l'app masque huit sports (AFL, netball, badminton, hockey sur gazon, tennis de table, crosse, fléchettes, snooker). Côté serveur, ils étaient déjà coupés au 21/12 (aucune compétition active, aucun match ni pronostic en attente), probablement par `tools/scope17.sql` lancé hors back-office. Le serveur et l'app proposent donc les mêmes sports.
- **Budget** : journal gratuit. Environ 83 € par mois si tous les flux sportifs payants sont pris (`node tools/budget.mjs`). Rien n'est souscrit.
- **À surveiller** : exactitude des premières éditions, conditions d'usage des flux de presse, éligibilité à PandaScore avant tout agenda e-sport.
