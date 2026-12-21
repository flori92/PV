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
- **Comptes** : mots de passe déjà fuités refusés par Supabase. **Turnstile** intégré le 21/12 (`web/captcha.js`, `core/captcha*.dart`) : un jeton par inscription, connexion et mot de passe oublié, invisible sauf en cas de doute. Les APK ouvrent `captcha.html` dans une vue web. Widget « PredVibe connexion », limité à predvibe.app et aux deux projets `*.pages.dev`. Supabase Auth fait le contrôle ; il ne vérifie ni l'action ni le nom d'hôte, d'où l'absence de localhost dans le widget.
- **Ordre d'activation** : l'app d'abord, le réglage Supabase ensuite. Un APK d'avant le 21/12 ne pourra plus se connecter ; les sessions ouvertes ne sont pas touchées.
- **Pare-feu predvibe.app** : chemins de scanners bloqués (.env, .git, wp-, .php…), méthodes autres que GET, HEAD et OPTIONS refusées, 400 requêtes par 10 s et par adresse au plus. Seuil large à cause des adresses partagées des opérateurs mobiles. Ces règles ne couvrent ni les adresses `*.pages.dev`, ni Supabase, que l'app appelle directement.
- **Inspection réseau** (21/12, sans compte) : aucune clé secrète ni adresse personnelle dans le code livré, aucune table visible, fonctions et administration refusées, fonctions serveur en 403. La clé `sb_publishable_` visible est publique par nature.
- **Cloudflare Tunnel** : écarté. Il sert à cacher un serveur à soi ; PredVibe n'en a pas (Pages et Supabase).
- **Restant** : activer le captcha dans Supabase (clé secrète saisie par l'utilisateur) ; filtre Cloudflare Access sur `admin.` (`predvibe-admin.pages.dev` devrait alors être fermé aussi) ; resserrer `connect-src` si l'on connaît un jour la liste fermée des hébergeurs de logos.
