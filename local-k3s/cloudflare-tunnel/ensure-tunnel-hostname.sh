#!/usr/bin/env bash
# Ensure Cloudflare DNS (CNAME → cfargotunnel) + tunnel ingress for a local K3s hostname.
#
# Error 1033 / blank tunnel usually means ontology.yourbrain.tech is an A record to the
# zone proxy IPs instead of a proxied CNAME to <tunnel-id>.cfargotunnel.com.
#
# Requires a Cloudflare API token (not a cloudflared run token):
#   Zone → DNS → Edit (zone: yourbrain.tech)
#   Account → Cloudflare Tunnel → Edit
#
# Usage:
#   export CLOUDFLARE_API_TOKEN='...'
#   ./ensure-tunnel-hostname.sh ontology
#
set -euo pipefail

HOST_SHORT="${1:-ontology}"
ZONE_NAME="${CLOUDFLARE_ZONE:-yourbrain.tech}"
FQDN="${HOST_SHORT}.${ZONE_NAME}"
TUNNEL_ID="${CLOUDFLARE_TUNNEL_ID:-9fa2dcc0-5e5e-4529-a9be-112e9074d42a}"
ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-d173dde737145d914346f2c970e8dfa}"

declare -A ORIGINS=(
  [ontology]="http://ontology-local-frontend-svc.ontology-local.svc.cluster.local:8080"
  [simulator]="http://simulator-local-frontend-svc.simulator-local.svc.cluster.local:8080"
  [ai-engine]="http://ai-engine-local-frontend-svc.ai-engine-local.svc.cluster.local:8080"
  [sre]="http://nexus-sre-local-frontend-svc.nexus-sre-local.svc.cluster.local:8080"
  [revup]="http://telco-revup-local-frontend-svc.telco-revup-local.svc.cluster.local:8080"
)

ORIGIN_SERVICE="${TUNNEL_ORIGIN:-${ORIGINS[$HOST_SHORT]:-}}"
if [[ -z "${ORIGIN_SERVICE}" ]]; then
  echo "Unknown host short name '${HOST_SHORT}' or set TUNNEL_ORIGIN=http://..." >&2
  exit 1
fi

if [[ -z "${CLOUDFLARE_API_TOKEN:-}" ]]; then
  cat <<EOF
CLOUDFLARE_API_TOKEN is not set.

Fix Error 1033 manually:

1. Zero Trust → Networks → Tunnels → nexus-stage-hostinger
   Confirm Tunnel ID is: ${TUNNEL_ID}
   Public Hostname / Route:
     Hostname: ${FQDN}
     Service:  ${ORIGIN_SERVICE}  (HTTP)

2. Cloudflare DNS → zone ${ZONE_NAME}
   Delete any A/AAAA record named "${HOST_SHORT}" that only points at Cloudflare IPs.
   Create proxied CNAME:
     Name:    ${HOST_SHORT}
     Target:  ${TUNNEL_ID}.cfargotunnel.com

3. Prefer a plain Public Hostname (HTTP origin). If the route shows "Published application",
   add an Access allow policy or recreate the route as hostname-only (see README.md).

4. Verify:
   curl -sS https://${FQDN}/health
   (UI root should return HTML; /health is nginx-only on frontends.)

Re-run with CLOUDFLARE_API_TOKEN set to apply DNS + ingress via API.
EOF
  exit 1
fi

cf_api() {
  local method="$1"
  local path="$2"
  local body="${3:-}"
  local tmp code
  tmp="$(mktemp)"
  if [[ -n "${body}" ]]; then
    code="$(curl -sS -o "${tmp}" -w "%{http_code}" -X "${method}" \
      "https://api.cloudflare.com/client/v4${path}" \
      -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
      -H "Content-Type: application/json" \
      --data "${body}")"
  else
    code="$(curl -sS -o "${tmp}" -w "%{http_code}" -X "${method}" \
      "https://api.cloudflare.com/client/v4${path}" \
      -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}")"
  fi
  if [[ "${code}" -ge 400 ]]; then
    echo "Cloudflare API ${method} ${path} failed (HTTP ${code}):" >&2
    cat "${tmp}" >&2
    rm -f "${tmp}"
    exit 1
  fi
  cat "${tmp}"
  rm -f "${tmp}"
}

echo "Zone ${ZONE_NAME}, hostname ${FQDN}, tunnel ${TUNNEL_ID}"
ZONE_JSON="$(cf_api GET "/zones?name=${ZONE_NAME}")"
ZONE_ID="$(echo "${ZONE_JSON}" | python3 -c "
import json, sys
r = json.load(sys.stdin).get('result') or []
if not r:
    sys.exit(1)
print(r[0]['id'])
")"

CNAME_TARGET="${TUNNEL_ID}.cfargotunnel.com"
echo "Ensuring DNS ${FQDN} → ${CNAME_TARGET} (proxied)..."
for rtype in A AAAA; do
  EXISTING="$(cf_api GET "/zones/${ZONE_ID}/dns_records?type=${rtype}&name=${FQDN}")"
  echo "${EXISTING}" | python3 -c "
import json, sys
for row in json.load(sys.stdin).get('result', []):
    print(row['id'])
" | while read -r rid; do
    [[ -z "${rid}" ]] && continue
    echo "  Removing conflicting ${rtype} record ${rid}..."
    cf_api DELETE "/zones/${ZONE_ID}/dns_records/${rid}" >/dev/null
  done
done

EXISTING="$(cf_api GET "/zones/${ZONE_ID}/dns_records?type=CNAME&name=${FQDN}")"
EXIST_ID="$(echo "${EXISTING}" | python3 -c "
import json,sys
j=json.load(sys.stdin)
for row in j.get('result', []):
    print(row['id'])
    break
" 2>/dev/null || true)"

PAYLOAD="$(python3 -c "import json; print(json.dumps({'type':'CNAME','name':'${HOST_SHORT}','content':'${CNAME_TARGET}','proxied':True}))")"
if [[ -n "${EXIST_ID}" ]]; then
  cf_api PUT "/zones/${ZONE_ID}/dns_records/${EXIST_ID}" "${PAYLOAD}" >/dev/null
  echo "  Updated CNAME."
else
  cf_api POST "/zones/${ZONE_ID}/dns_records" "${PAYLOAD}" >/dev/null
  echo "  Created CNAME."
fi

echo "Ensuring tunnel ingress..."
CFG_JSON="$(cf_api GET "/accounts/${ACCOUNT_ID}/cfd_tunnel/${TUNNEL_ID}/configurations")"
UPDATED="$(echo "${CFG_JSON}" | python3 -c "
import json, sys
host = '${FQDN}'
origin = '${ORIGIN_SERVICE}'
raw = json.load(sys.stdin)
cfg = raw.get('result', {}).get('config') or raw.get('result') or {}
ingress = list(cfg.get('ingress') or [])
if not any(r.get('hostname') == host for r in ingress):
    catch = ingress[-1:] if ingress and not ingress[-1].get('hostname') else [{'service': 'http_status:404'}]
    middle = ingress[:-1] if ingress and not ingress[-1].get('hostname') else ingress
    ingress = middle + [{'hostname': host, 'service': origin}] + catch
    cfg['ingress'] = ingress
    cfg.setdefault('warp-routing', {'enabled': False})
    print(json.dumps({'config': cfg}))
else:
    print('')
")"

if [[ -n "${UPDATED}" ]]; then
  cf_api PUT "/accounts/${ACCOUNT_ID}/cfd_tunnel/${TUNNEL_ID}/configurations" "${UPDATED}" >/dev/null
  echo "  Ingress updated."
else
  echo "  Ingress already includes ${FQDN}."
fi

echo "Waiting for https://${FQDN}/ ..."
for _ in $(seq 1 18); do
  if curl -sS -m 8 -f "https://${FQDN}/" | head -c 200 | grep -qi '<html'; then
    echo "OK: https://${FQDN}/ serves the UI"
    exit 0
  fi
  sleep 5
done
echo "DNS/ingress updated; browser may need a minute. Try: curl -sS https://${FQDN}/" >&2
exit 1