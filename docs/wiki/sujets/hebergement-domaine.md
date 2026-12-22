---
maj: 2026-12-21
sources: [docs/EXPLOITATION.md, tools/deploy_web.sh, tools/domain_activate.sh]
---
# Hébergement, PWA, domaine et e-mails

- **Sites** : trois projets Cloudflare Pages (predvibe, predvibe-app, predvibe-admin), republiés par `bash tools/deploy_web.sh`. Les adresses `*.workers.dev` ont été abandonnées : elles contenaient le nom du compte.
- **PWA** : manifeste complet et bouton « Installer l'app » (Android : invitation du navigateur ; iPhone : Partager puis « Sur l'écran d'accueil »). C'est la voie retenue pour l'instant ([décision](../decisions/2026-12-19-pwa-avant-stores.md)).
- **Domaine predvibe.app** (acheté le 21/12, [décision](../decisions/2026-12-21-domaine-predvibe-app.md)) : `predvibe.app` et `www` mènent directement à l'app depuis le 22/12 (redirection 302 dans `apps/site/_redirects` ; la page de présentation est retirée, `/privacy/`, `/annonceurs/` et `/assets/` restent), `app` à l'app web et `admin` au back-office, tous en HTTPS (200 vérifié). Zone durcie : SSL strict, HTTPS forcé, TLS 1.2 minimum, TLS 1.3, DNSSEC. L'option de masquage des e-mails et Rocket Loader sont coupés, car ils injectent des scripts que la CSP refuserait. Un DMARC `p=none` est en place. `contact@` et `support@` sont transférés vers la boîte de l'éditeur.
- **Supabase** : Site URL `https://app.predvibe.app`, ajoutée aux redirections ; les modèles d'e-mails pointent vers predvibe.app (`supabase config push`, qui ne touche pas au SMTP Brevo).
- **E-mails** : Brevo en SMTP dans Supabase (offre gratuite, 300 par jour). Expéditeur provisoire tant que le domaine n'est pas authentifié. Neuf modèles bilingues générés par `tools/email_templates.py`.
- **Brevo** (21/12) : predvibe.app authentifié et vérifié, avec la méthode manuelle (Brevo n'a aucun accès à Cloudflare). Enregistrements : code Brevo (TXT @), DKIM `brevo1` et `brevo2._domainkey` (CNAME non proxifiés), SPF fusionné `include:_spf.mx.cloudflare.net include:spf.brevo.com`, DMARC `p=none; rua=mailto:rua@dmarc.brevo.com`. Expéditeur actif : « PredVibe <noreply@predvibe.app> ».
- **Supabase SMTP** (21/12) : Sender email `noreply@predvibe.app`, changé dans le tableau de bord. Piège : `supabase config push` refuse cette section sans le mot de passe SMTP ; dans le tableau de bord, un mot de passe laissé vide est conservé.
- **Reste** : après quelques semaines de rapports DMARC sans anomalie, passer à `p=quarantine`.
- **Piège du 21/12** : « site inaccessible » (ERR_QUIC_PROTOCOL_ERROR) sur un réseau d'entreprise protégé par Fortinet. Son filtre DNS renvoyait 208.91.112.55, la page de blocage de FortiGuard, au lieu de Cloudflare. Le site répondait normalement par un DNS public. Remède : faire autoriser ou classer `predvibe.app` (FortiGuard), et tester en 4G. Les adresses `*.pages.dev` servent de secours.
