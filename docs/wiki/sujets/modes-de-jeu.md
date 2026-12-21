---
maj: 2026-12-19
sources: [supabase/migrations/20261219120000_challenges_live_clubs.sql, PDF « PredVibe V2 Expérience joueur » fourni le 19/12]
---
# Modes de jeu

- **Tickets** : simples (jusqu'à 20 par bulletin) ou combiné (2 à 5 matchs, [une seule erreur rend une partie des jetons](../decisions/2026-12-21-combine-une-erreur.md)). Limites du jour : 10 bulletins et 2 000 VC.
- **VibeRank, divisions, Hall of Fame, VibeQuiz, VibeWrapped, VibeAI, tendances, boutique cosmétique, carte joueur** (avec choix des informations partagées).
- **Ligues** : privées ou publiques, duels, coupes ; **clubs** avec emblème, couleur, admission sur demande et palmarès.
- **Défis V2** (sans VC, règlement par `app.settle_challenges`, XP au vainqueur) : Last Man Standing, Perfect Score, MultiSport, VibeBattle (1v1, 2v2, 5v5, club contre club), événements officiels et VibePredict créés dans le back-office (onglet « Défis »).
- **Salon de match**, **VibeNation**, **VibeAwards**, **VibeAcademy**, **VibeReplay** (défis terminés).

## Où les trouver
La page « Découvrir » (`features/discover.dart`) regroupe toutes ces pages, rangées par usage. On y accède par les raccourcis de l'accueil (« Tout découvrir », « Boutique », « Défis »…) et par l'icône boussole sur ordinateur. Avant le 21/12, la plupart n'étaient accessibles qu'en bas du profil, et l'utilisateur les croyait disparues : **toute nouvelle page doit y être ajoutée**. Le journal n'y figure que si `PV_DESK` est activé.

## Hors de portée gratuitement (vérifié le 19/12)
- VibeFantasy, compositions et déroulé en direct : la clé gratuite de TheSportsDB coupe chaque réponse à 5 éléments ; API-Football gratuit plafonne à 100 requêtes par jour (offre Pro à 19 $/mois).
- VibeTV : droits de diffusion. VibeNews : seulement des titres avec liens, à étudier.
