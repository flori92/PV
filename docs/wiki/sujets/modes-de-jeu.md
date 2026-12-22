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

## VibeQuiz : l'échelle au million de points (22/12/2026)
- 15 questions, une partie par jour (UTC). Barème : 100 à 1 000 000 **points**, qui ne sont ni des VC ni de l'argent. XP : 15 au 1er palier, 40 au 2e, 100 pour les quinze.
- Temps : 20 s (questions 1 à 5), 30 s (6 à 10), 45 s (11 à 15). Il est tenu par le serveur, avec 3 s de tolérance réseau, et court même app fermée.
- Paliers après la 5e et la 10e question. Erreur ou temps dépassé : retour au palier. Partir : tout est gardé.
- Jokers, une fois chacun : 50/50, 2e chance, autre question.
- Questions : table `app.quiz_questions` (trois niveaux) plus trois questions tirées de vrais résultats des cinq grands championnats et de la Ligue des champions. Pas de question vue dans les 14 derniers jours tant que la banque le permet.
- Classement : meilleur score de la semaine. Le trophée annuel additionne les points.
- **Limite** : 23 questions de niveau 3 seulement ; les joueurs quotidiens reverront les mêmes. Ajouter des questions par migration.
- **Ne pas reprendre** le nom, la musique ni l'habillage de l'émission télévisée : marque protégée.
- Les anciennes fonctions `vibe_quiz` et `submit_vibe_quiz` restent en service pour les apps pas encore mises à jour.
- Code : migration `20261222120000_quiz_ladder`, `features/vibe_quiz.dart`.
