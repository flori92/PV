---
maj: 2026-12-21
sources: [docs/SECURITE.md, tools/deploy_web.sh, conseillers Supabase du 21/12]
---
# Sécurité (état au 21/12/2026)

- **Supabase** : la seule remarque des conseillers est « RLS sans règle » sur les tables du schéma `app`. C'est voulu : tout est refusé par défaut, et l'accès passe uniquement par les fonctions contrôlées. Ni `anon` ni `authenticated` n'ont accès au schéma `app` ; aucune fonction publique n'est appelable sans compte. Le bucket `banners` est public en lecture, et seuls les responsables peuvent y écrire. Le bucket `predvibe-desk` est privé.
- **Fonctions serveur** : `sync` et `vibe-desk` refusent toute écriture sans le secret de synchronisation (403 vérifié). Les lectures publiques de `vibe-desk` (list, article, sport) ne lisent que le stockage et n'appellent aucun fournisseur.
- **Web (Cloudflare Pages)** : HSTS, X-Frame-Options DENY, nosniff, Referrer-Policy no-referrer et Cross-Origin-Opener-Policy sur les trois sites. L'app et le back-office ont une CSP stricte : scripts locaux uniquement (plus aucun script en ligne, `install.js`), WebAssembly autorisé, connexions en HTTPS seulement. Le site public interdit tout script.
- **Contrôle avant mise en ligne** : `PV_BRANCH=<nom> bash tools/deploy_web.sh` publie sur `<nom>.predvibe-app.pages.dev` ; vérifier la console (aucune violation de CSP), puis republier sur main.
- **Firebase** : non utilisé. Il ne servirait qu'aux notifications push natives.
- **Comptes** : mots de passe déjà fuités refusés par Supabase (activé). Captcha désactivé au 21/12 : l'activer demande d'abord d'intégrer Turnstile dans l'app, sinon plus personne ne peut s'inscrire ni se connecter.
- **Restant** : captcha Turnstile avant l'ouverture au public ; filtre Cloudflare Access sur `admin.` (`predvibe-admin.pages.dev` devrait alors être fermé aussi) ; resserrer `connect-src` si l'on connaît un jour la liste fermée des hébergeurs de logos.
