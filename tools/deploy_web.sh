#!/usr/bin/env bash
# Publie sur Cloudflare le site public, l'app web et le back-office : tools/deploy_web.sh [adresse de l'app]
# Prérequis : Flutter, cf connecté (cf auth login). Chaque site est un Worker statique nommé d'après son dossier.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_URL="${1:-https://predvibe-app.florifavi.workers.dev/}"
OUT="$(mktemp -d)"
HEADERS='/*
  X-Frame-Options: DENY
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin'

(cd apps/mobile
 flutter build web --no-web-resources-cdn --dart-define-from-file=config/production.json -o "$OUT/predvibe-app/dist"
 flutter build web --no-web-resources-cdn -t lib/admin/main.dart --dart-define-from-file=config/production.json -o "$OUT/predvibe-admin/dist")
mkdir -p "$OUT/predvibe-site" && cp -r apps/site "$OUT/predvibe-site/dist"
grep -rl '%APP_URL%' "$OUT/predvibe-site/dist" | xargs sed -i "s#%APP_URL%#$APP_URL#g"

printf '%s\n' "$HEADERS" > "$OUT/predvibe-app/dist/_headers"
printf '%s\n' "$HEADERS" > "$OUT/predvibe-site/dist/_headers"
printf '%s\n  X-Robots-Tag: noindex, nofollow\n' "$HEADERS" > "$OUT/predvibe-admin/dist/_headers"
printf 'User-agent: *\nDisallow: /\n' > "$OUT/predvibe-admin/dist/robots.txt"

for w in predvibe-site predvibe-app predvibe-admin; do (cd "$OUT/$w" && cf deploy dist); done
rm -rf "$OUT"
