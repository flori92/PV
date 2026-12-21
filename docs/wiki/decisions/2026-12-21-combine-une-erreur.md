# Combiné : une seule erreur ne fait plus tout perdre

Décidé par l'utilisateur le 21/12/2026.

| Matchs joués | Une erreur | Deux erreurs ou plus |
| --- | --- | --- |
| 5 | 50 % de la mise rendue | 0 |
| 4 | 40 % | 0 |
| 3 | 25 % | 0 |
| 2 | 0 | 0 |

- **Pourquoi pas plus** : payer les bons choix avec une pénalité ferait gagner un ticket raté. Jamais plus de la moitié de la mise.
- **Matchs annulés** : ils ne comptent pas (5 matchs dont 1 annulé = barème de 4).
- **Anciens tickets** : règle d'origine (`app.tickets.rescue = false`), même si un résultat est corrigé.
- **Statut** : le ticket reste `lost`, avec un `payout` supérieur à 0 ; l'app affiche « Presque réussi ». Le portefeuille note « Jetons rendus ».
- Barème en deux endroits à garder identiques : `app.rescue_payout` (serveur, fait foi) et `rescueFor` (app, affichage).
- **À surveiller** : la règle ajoute un peu de jetons en circulation (au plus environ 20 % de la mise d'un combiné de 5, en moyenne). VibeRank n'est pas concerné.
