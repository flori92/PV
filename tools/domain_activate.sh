#!/usr/bin/env bash
# À lancer une fois predvibe.eu.org validé par EU.org (zone Cloudflare « active ») :
#   bash tools/domain_activate.sh <adresse de réception> [domaine, par défaut predvibe.eu.org]
# Active le routage e-mail, fait suivre contact@ et support@ vers l'adresse donnée,
# puis republie les sites avec l'adresse définitive de l'app.
set -euo pipefail
DEST="${1:?Adresse de réception requise (déjà vérifiée dans Cloudflare Email Routing)}"
ZONE="${2:-predvibe.eu.org}"
ZID=$(cf zones list | python -c "import sys,json;t=sys.stdin.read();print(next(z['id'] for z in json.loads(t[t.index('['):]) if z['name']=='$ZONE'))")
STATUS=$(cf zones list | python -c "import sys,json;t=sys.stdin.read();print(next(z['status'] for z in json.loads(t[t.index('['):]) if z['name']=='$ZONE'))")
[ "$STATUS" = active ] || { echo "Zone $ZONE encore « $STATUS » : EU.org n'a pas fini." >&2; exit 1; }
# Adresses du site, de l'app et du back-office (sans effet si elles existent déjà).
for pair in predvibe:@ predvibe:www predvibe-app:app predvibe-admin:admin; do
  host=$([ "${pair#*:}" = @ ] && echo "$ZONE" || echo "${pair#*:}.$ZONE")
  cf dns records create -z "$ZID" --body "{\"type\":\"CNAME\",\"name\":\"${pair#*:}\",\"content\":\"${pair%%:*}.pages.dev\",\"proxied\":true}" >/dev/null 2>&1 || true
  cf pages domains create "${pair%%:*}" --name "$host" >/dev/null 2>&1 || true
  echo "$host -> ${pair%%:*}"
done
cf dns records create -z "$ZID" --body '{"type":"TXT","name":"_dmarc","content":"\"v=DMARC1; p=none\""}' >/dev/null 2>&1 || true
cf email-routing enable -z "$ZID" >/dev/null
for local in contact support; do
  cf email-routing rules create -z "$ZID" --body "{\"name\":\"$local\",\"enabled\":true,\"matchers\":[{\"type\":\"literal\",\"field\":\"to\",\"value\":\"$local@$ZONE\"}],\"actions\":[{\"type\":\"forward\",\"value\":[\"$DEST\"]}]}" >/dev/null
  echo "$local@$ZONE -> réception configurée"
done
bash "$(dirname "$0")/deploy_web.sh" "https://app.$ZONE/"
