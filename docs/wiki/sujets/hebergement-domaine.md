---
maj: 2026-12-19
sources: [docs/EXPLOITATION.md, tools/deploy_web.sh, tools/domain_activate.sh]
---
# Hébergement, PWA, domaine et e-mails

- **Sites** : trois projets Cloudflare Pages (predvibe, predvibe-app, predvibe-admin), republiés par `bash tools/deploy_web.sh`. Les adresses `*.workers.dev` ont été abandonnées : elles contenaient le nom du compte.
- **PWA** : manifeste complet et bouton « Installer l'app » (Android : invitation du navigateur ; iPhone : Partager puis « Sur l'écran d'accueil »). C'est la voie retenue pour l'instant ([décision](../decisions/2026-12-19-pwa-avant-stores.md)).
- **Domaine predvibe.eu.org** : demande EU.org en attente (encore inexistant le 19/12). La zone Cloudflare est prête : CNAME pour la racine, www, app et admin, DMARC `p=none`, domaines rattachés aux projets Pages. Le transfert de contact@ et support@ exige une zone active : `tools/domain_activate.sh` le fera.
- **E-mails** : Brevo en SMTP dans Supabase (offre gratuite, 300 par jour). Expéditeur provisoire tant que le domaine n'est pas authentifié. Neuf modèles bilingues générés par `tools/email_templates.py`.
- **À faire après validation** : script d'activation, Site URL Supabase sur `https://app.predvibe.eu.org`, domaine et DKIM chez Brevo, DMARC durci.
