# Lecteur vidéo et émissions en direct

Mis à jour le 21/12/2026.

## Lecteur intégré
- Toute vidéo se lit dans PredVibe (`playVideo`, `core/embed*.dart`), en mode sans cookie. Rien n'est chargé avant le toucher : forfait data et vie privée.
- Certaines chaînes interdisent la lecture hors de YouTube : NBA, NFL, LaLiga, Ligue 1, UEFA, FIFA, F1, MLB… (13 sur 35 au 21/12). Colonne `video_channels.embed` : à `false`, l'app ouvre YouTube directement. Une chaîne de club ajoutée par le robot est supposée lisible ; le bouton « Ouvrir dans YouTube » reste donc toujours visible. Le serveur ne peut pas détecter l'interdiction, seul un vrai lecteur la révèle (erreur 150).
- **Ne jamais contourner cette interdiction** (extraire le flux vidéo, passer par un site relais) : contraire aux conditions de YouTube et aux droits de diffusion, avec risque de retrait des stores ; et les adresses extraites expirent en quelques heures. À la place : les vidéos lisibles dans l'app passent d'abord, et les autres s'ouvrent dans une fenêtre intégrée sur Android et iOS (`openLink(inApp: true)`), dans un nouvel onglet sur le web.
- **Piège, erreur 153** : YouTube refuse un lecteur dont la page ne s'identifie pas. Notre site envoie `no-referrer` ; le cadre porte donc sa propre règle `strict-origin-when-cross-origin`. Les apps Android et iOS passent par `lecteur.html`, qui doit rester en ligne.
- La règle de sécurité du site (CSP, `tools/deploy_web.sh`) n'autorise que `www.youtube-nocookie.com` et Turnstile.

## Vidéos du jour (automatiques)
L'accueil et la page « Vidéos du jour » (`/videos`) montrent trois rubriques : **Résumés**, **Buts et actions**, **Émissions**. Le jour le plus récent passe d'abord, puis les équipes suivies, les vidéos reliées à un match, et celles lisibles dans l'app. Rien n'est choisi à la main.

- **Relevé** : les flux publics des ligues et des diffuseurs (beIN France, CANAL+ Sport, L'Équipe, Sky, TNT, CBS Golazo, ESPN…) toutes les 20 minutes environ, ceux des clubs toutes les 45 minutes autour de leurs matchs. L'app se recharge toutes les 10 minutes.
- **Classement** : `kindOf` lit le titre en six langues. Jeunes, archives, rediffusions intégrales et titres de paris restent hors rubrique.
- **Lien avec le match** : `matchOf` compare les noms des clubs aux matchs des cinq jours précédents. Au moindre doute, aucun lien. La vidéo apparaît alors aussi sur la page du match, avec un bouton « Voir le match » dans le lecteur.
- **Limites** : un flux ne donne que 15 titres ; la liste `UULF…` écarte les Shorts (non documentée par YouTube, repli automatique sur le flux normal). Une chaîne ne remplit jamais plus de 4 places par jour.
- Ajouter une chaîne : vérifier d'abord ses titres et la lecture dans un vrai lecteur. Un nom proche peut cacher autre chose (une chaîne d'église pour « caftv »).

## Émissions PredVibe
Back-office, onglet « Émissions » : titre, lien du direct, début, durée. La carte apparaît seule en tête de l'accueil 24 h avant, passe « EN DIRECT » à l'heure dite, se lit sur place, disparaît à la fin. « Terminer » la retire tout de suite.

- **YouTube** : créer le direct (même programmé) dans YouTube Studio, coller son lien.
- **TikTok** : son lecteur officiel ne couvre que les vidéos publiées, pas les directs (vérifié le 21/12). La carte ouvre TikTok.
- **Conseil** : diffuser en même temps sur les deux avec un logiciel de multidiffusion (OBS, Streamlabs, Restream) et coller le lien YouTube dans PredVibe.
- Droits : aucune image de match sans accord ; ni pari ni bookmaker. La déclaration est gardée dans l'audit.

## Plus tard
Détection automatique du direct dès qu'il démarre, sans passer par le back-office : possible avec une clé gratuite YouTube Data API, une fois la chaîne créée.
