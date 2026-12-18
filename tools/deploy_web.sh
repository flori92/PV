#!/usr/bin/env bash
# Publie sur Cloudflare Pages le site public, l'app web et le back-office : tools/deploy_web.sh [adresse de l'app]
# Prérequis : Flutter et Wrangler connecté (npx wrangler login). Projets Pages : predvibe, predvibe-app, predvibe-admin.
# Pages plutôt que Workers : les adresses *.pages.dev ne contiennent pas le nom du compte Cloudflare.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_URL="${1:-https://predvibe-app.pages.dev/}"
if [[ ! "$APP_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._/-]*)?$ ]]; then
  echo "Adresse HTTPS de l’application invalide." >&2
  exit 2
fi
OUT="$(mktemp -d)"
HEADERS="/*
  X-Frame-Options: DENY
  X-Content-Type-Options: nosniff
  Referrer-Policy: no-referrer
  Permissions-Policy: camera=(), microphone=(), geolocation=()
  Content-Security-Policy: base-uri 'self'; object-src 'none'; frame-ancestors 'none'; form-action 'self'"

(cd apps/mobile
 flutter build web --no-web-resources-cdn --dart-define-from-file=config/production.json -o "$OUT/app"
 flutter build web --no-web-resources-cdn -t lib/admin/main.dart --dart-define-from-file=config/production.json -o "$OUT/admin")
cp -r apps/site "$OUT/site"
grep -rl '%APP_URL%' "$OUT/site" | xargs sed -i "s#%APP_URL%#$APP_URL#g"

printf '%s\n' "$HEADERS" > "$OUT/app/_headers"
printf "%s; default-src 'self'; script-src 'none'; frame-src 'none'; connect-src 'none'\n" "$HEADERS" > "$OUT/site/_headers"
printf '%s\n  X-Robots-Tag: noindex, nofollow\n' "$HEADERS" > "$OUT/admin/_headers"
printf 'User-agent: *\nDisallow: /\n' > "$OUT/admin/robots.txt"

export WRANGLER_HIDE_BANNER=true
for pair in predvibe:site predvibe-app:app predvibe-admin:admin; do
  npx -y wrangler@4 pages deploy "$OUT/${pair#*:}" --project-name "${pair%%:*}" --branch main --commit-dirty=true
done
rm -rf "$OUT"
