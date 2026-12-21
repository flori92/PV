---
maj: 2026-12-19
sources: [README.md, docs/PERIMETRE.md, docs/EXPLOITATION.md]
---
# PredVibe

Jeu social gratuit de pronostics sportifs, réservé aux 18 ans et plus. Jetons virtuels (VibeCoins) sans valeur, aucun paiement. Public visé d'abord en Afrique francophone (Cameroun), en français et en anglais.

## Où on en est (19/12/2026)
- Serveur Supabase en production (`iexlwazheuxdefidnjbn`), 20 sports et environ 47 championnats.
- Toutes les fonctions du PDF « V2 Expérience joueur » qui ne demandent pas de données payantes sont en ligne (voir [modes-de-jeu](sujets/modes-de-jeu.md)).
- App web installable (PWA) : https://app.predvibe.app ; back-office : https://admin.predvibe.app ; site : https://predvibe.app (les adresses `*.pages.dev` restent valables).
- Fichiers Android signés dans `livrables/` (hors dépôt).
- Le dossier est partagé avec un second agent (Grok, dans Cursor) qui modifie aussi le code : relire son travail avant de l'appliquer en production.

- **Mise en production complète le 21/12** : photo et avatars, cadres illustrés, suivi des équipes, alertes de match (guide : [AVATARS-ALERTES](../AVATARS-ALERTES.md)). La démo n'est plus distribuée.
- **Données le 21/12** : API-Sports toujours en pause ; calendriers NBA/NHL complétés et résultats de la nuit récupérés. Voir [sources-donnees](sujets/sources-donnees.md).

## Prochaines étapes
1. Authentifier predvibe.app chez Brevo pour envoyer depuis noreply@predvibe.app ([détails](sujets/hebergement-domaine.md)).
2. Choisir les abonnements de données pour le journal et les agendas ([détails](sujets/journal-agendas.md)).
3. Plus tard : Google Play (test fermé obligatoire de 12 testeurs pendant 14 jours).
