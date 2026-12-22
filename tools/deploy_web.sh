#!/usr/bin/env bash
# Publie sur Cloudflare Pages le site public, l'app web et le back-office : tools/deploy_web.sh [adresse de l'app]
# Prérequis : Flutter et Wrangler connecté (npx wrangler login). Projets Pages : predvibe, predvibe-app, predvibe-admin.
# Pages plutôt que Workers : les adresses *.pages.dev ne contiennent pas le nom du compte Cloudflare.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_URL="${1:-https://app.predvibe.app/}"
if [[ ! "$APP_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._/-]*)?$ ]]; then
  echo "Adresse HTTPS de l’application invalide." >&2
  exit 2
fi
OUT="$(mktemp -d)"
HEADERS="/*
  Strict-Transport-Security: max-age=31536000; includeSubDomains
  X-Frame-Options: DENY
  X-Content-Type-Options: nosniff
  Referrer-Policy: no-referrer
  Cross-Origin-Opener-Policy: same-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()
  Content-Security-Policy: base-uri 'self'; object-src 'none'; frame-ancestors 'none'; form-action 'self'"
SUPA=$(python -c "import json;print(json.load(open('apps/mobile/config/production.json'))['SUPABASE_URL'])")
# Flutter web : scripts locaux seulement (aucun script en ligne), WebAssembly autorisé ;
# images et polices de secours externes permises, connexions limitées à HTTPS.
FLUTTER_CSP="; default-src 'self'; script-src 'self' 'wasm-unsafe-eval' https://challenges.cloudflare.com; worker-src 'self' blob:; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https:; font-src 'self' data: https://fonts.gstatic.com; connect-src 'self' https: ${SUPA/https/wss}; manifest-src 'self'; frame-src https://challenges.cloudflare.com https://www.youtube-nocookie.com"

(cd apps/mobile
 # WebAssembly : ouverture deux à trois fois plus rapide ; les navigateurs trop anciens reçoivent la version JavaScript.
 flutter build web --wasm --no-web-resources-cdn --dart-define-from-file=config/production.json -o "$OUT/app"
 flutter build web --no-web-resources-cdn -t lib/admin/main.dart --dart-define-from-file=config/production.json -o "$OUT/admin")
# Le back-office s'installe sous son propre nom, sans forcer le mode portrait.
python - "$OUT/admin" <<'PY'
import json, sys
d = sys.argv[1]
with open(d + '/manifest.json', encoding='utf8') as f: m = json.load(f)
m.update(name='PredVibe Admin', short_name='PV Admin', description='Back-office PredVibe.')
m.pop('orientation', None)
with open(d + '/manifest.json', 'w', encoding='utf8') as f: json.dump(m, f, ensure_ascii=False, indent=2)
with open(d + '/index.html', encoding='utf8') as f: h = f.read()
old = 'name="apple-mobile-web-app-title" content="PredVibe"'
assert old in h
with open(d + '/index.html', 'w', encoding='utf8') as f: f.write(h.replace(old, old[:-1] + ' Admin"').replace('<title>PredVibe</title>', '<title>PredVibe Admin</title>'))
PY
# Une version de cache par publication ; le back-office reste sans cache.
sed -i "s/__VERSION__/$(date -u +%Y%m%d%H%M%S)/" "$OUT/app/pv-worker.js"
rm "$OUT/admin/pv-worker.js"
cp -r apps/site "$OUT/site"
grep -rl '%APP_URL%' "$OUT/site" | xargs sed -i "s#%APP_URL%#$APP_URL#g"

# « private » : sinon le domaine impose quatre heures de cache navigateur aux scripts, même avec « no-cache » seul.
printf '%s%s\n/*.js\n  Cache-Control: private, no-cache\n/stades/*\n  Cache-Control: public, max-age=2592000\n' "$HEADERS" "$FLUTTER_CSP" > "$OUT/app/_headers"
printf "%s; default-src 'self'; script-src 'none'; frame-src 'none'; connect-src 'none'\n" "$HEADERS" > "$OUT/site/_headers"
printf '%s%s\n  X-Robots-Tag: noindex, nofollow\n' "$HEADERS" "$FLUTTER_CSP" > "$OUT/admin/_headers"
printf 'User-agent: *\nDisallow: /\n' > "$OUT/admin/robots.txt"

export WRANGLER_HIDE_BANNER=true
for pair in predvibe:site predvibe-app:app predvibe-admin:admin; do
  npx -y wrangler@4 pages deploy "$OUT/${pair#*:}" --project-name "${pair%%:*}" --branch "${PV_BRANCH:-main}" --commit-dirty=true
done
rm -rf "$OUT"
