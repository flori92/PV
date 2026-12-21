# Lecteur vidéo et émissions en direct

Mis à jour le 21/12/2026.

## Lecteur intégré
- Toute vidéo se lit dans PredVibe (`playVideo`, `core/embed*.dart`), en mode sans cookie. Rien n'est chargé avant le toucher : forfait data et vie privée.
- Certaines chaînes interdisent la lecture hors de YouTube : NBA, NFL, LaLiga, Ligue 1, UEFA, FIFA, F1, MLB… (13 sur 35 au 21/12). Colonne `video_channels.embed` : à `false`, l'app ouvre YouTube directement. Une chaîne de club ajoutée par le robot est supposée lisible ; le bouton « Ouvrir dans YouTube » reste donc toujours visible. Le serveur ne peut pas détecter l'interdiction, seul un vrai lecteur la révèle (erreur 150).
- **Piège, erreur 153** : YouTube refuse un lecteur dont la page ne s'identifie pas. Notre site envoie `no-referrer` ; le cadre porte donc sa propre règle `strict-origin-when-cross-origin`. Les apps Android et iOS passent par `lecteur.html`, qui doit rester en ligne.
- La règle de sécurité du site (CSP, `tools/deploy_web.sh`) n'autorise que `www.youtube-nocookie.com` et Turnstile.

## Émissions PredVibe
Back-office, onglet « Émissions » : titre, lien du direct, début, durée. La carte apparaît seule en tête de l'accueil 24 h avant, passe « EN DIRECT » à l'heure dite, se lit sur place, disparaît à la fin. « Terminer » la retire tout de suite.

- **YouTube** : créer le direct (même programmé) dans YouTube Studio, coller son lien.
- **TikTok** : son lecteur officiel ne couvre que les vidéos publiées, pas les directs (vérifié le 21/12). La carte ouvre TikTok.
- **Conseil** : diffuser en même temps sur les deux avec un logiciel de multidiffusion (OBS, Streamlabs, Restream) et coller le lien YouTube dans PredVibe.
- Droits : aucune image de match sans accord ; ni pari ni bookmaker. La déclaration est gardée dans l'audit.

## Plus tard
Détection automatique du direct dès qu'il démarre, sans passer par le back-office : possible avec une clé gratuite YouTube Data API, une fois la chaîne créée.
