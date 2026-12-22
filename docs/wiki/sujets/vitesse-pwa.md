# Vitesse de la PWA

Mis à jour le 22/12/2026. Mesures : Chrome, processeur ralenti 4 fois, 1,6 Mb/s et 150 ms de délai, une mesure à la fois.

| | Avant | Après |
| --- | --- | --- |
| Premier affichage | écran vide | 1,3 s |
| Première visite, app prête | 33,9 s | 19,1 s |
| 2e ouverture | 6,2 s | 2,7 s |
| Ouvertures suivantes | 3,6 s | 1,1 s |
| Téléchargé la première fois | 4,5 Mo | 3,1 Mo |

## Ce qui est en place
- **Moteur WebAssembly** (`--wasm`, app seulement) : le plus gros gain à l'ouverture. Repli JavaScript automatique. Poids presque égal : c'est le démarrage qui change, d'où l'importance de mesurer.
- **Cache de l'app** (`web/pv-worker.js`) : une version complète par publication, numéro posé par `deploy_web.sh`. Mise à jour en arrière-plan, visible à l'ouverture suivante. Une coupure laisse l'ancienne version intacte. Pas de cache pour le back-office. Test : `tools/pv_worker.test.ts`.
- **Écran de démarrage** en HTML (`index.html`, `boot.js`).
- **Données connues d'abord** (`readProvider`) : copie de moins de 12 h affichée une fois à l'ouverture, puis remplacée par le serveur. Après une action, toujours le serveur.
- **Polices réduites** (`tools/reduce_fonts.py`) : caractères latins, 936 → 237 Ko. Autres écritures : police de secours.

## Pièges
- Deux mesures en parallèle se faussent. Le navigateur intégré à l'outil bloque les caches d'app : mesurer dans un vrai Chrome.
- **Retirer le cache en urgence** : publier un `pv-worker.js` qui vide les caches et se désinscrit. Supprimer le fichier ne suffit pas.
- WebAssembly traite `1` et `1.0` comme deux types, comme Android : lire les nombres du serveur en `num` s'ils peuvent avoir des décimales.
- **Mise à jour visible sans intervention (22/12)** : `boot.js` recharge la page dès que la nouvelle version est installée, sauf si le joueur a déjà touché l'écran. Au retour après cinq minutes d'absence, l'app cherche une mise à jour, ou recharge celle déjà prête. Avant, il fallait ouvrir l'app deux fois.
- **Piège du domaine** : la zone Cloudflare impose quatre heures de cache navigateur aux `.js` de `app.predvibe.app`, pas à `pages.dev`. D’où `Cache-Control: private, no-cache` (« no-cache » seul est ignoré) sur `/*.js` dans `tools/deploy_web.sh`.
