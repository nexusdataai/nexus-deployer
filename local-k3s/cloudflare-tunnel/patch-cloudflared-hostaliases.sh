#!/usr/bin/env bash
# cloudflared resolves *.svc.cluster.local via Cloudflare DNS (not kube-dns), which
# yields 127.0.0.1/::1 and Error 502. Pin origins with pod hostAliases (stable ClusterIPs).
set -euo pipefail
export KUBECONFIG="${KUBECONFIG:-/opt/mycode/nexus/nexus-deployer/aws-login/.kube/config}"
CTX="${KUBE_CONTEXT:-local-cluster}"

lookup_svc_ip() {
  local ns="$1" svc="$2"
  kubectl --context "$CTX" get svc -n "$ns" "$svc" -o jsonpath='{.spec.clusterIP}' 2>/dev/null || true
}

declare -a ALIASES=()
add_alias() {
  local ip="$1" host="$2"
  [[ -z "$ip" || "$ip" == "None" ]] && return 0
  ALIASES+=("{\"ip\":\"${ip}\",\"hostnames\":[\"${host}\"]}")
}

add_alias "$(lookup_svc_ip ontology-local ontology-local-frontend-svc)" \
  "ontology-local-frontend-svc.ontology-local.svc.cluster.local"
add_alias "$(lookup_svc_ip ai-engine-local ai-engine-local-frontend-svc)" \
  "ai-engine-local-frontend-svc.ai-engine-local.svc.cluster.local"
add_alias "$(lookup_svc_ip simulator-local simulator-local-frontend-svc)" \
  "simulator-local-frontend-svc.simulator-local.svc.cluster.local"
add_alias "$(lookup_svc_ip nexus-sre-local nexus-sre-local-frontend-svc)" \
  "nexus-sre-local-frontend-svc.nexus-sre-local.svc.cluster.local"
add_alias "$(lookup_svc_ip telco-revup-local telco-revup-local-frontend-svc)" \
  "telco-revup-local-frontend-svc.telco-revup-local.svc.cluster.local"

if [[ ${#ALIASES[@]} -eq 0 ]]; then
  echo "No frontend ClusterIPs found — deploy capabilities first." >&2
  exit 1
fi

HOSTALIASES_JSON=$(printf '%s\n' "${ALIASES[@]}" | paste -sd, -)
PATCH="{\"spec\":{\"template\":{\"spec\":{\"hostAliases\":[${HOSTALIASES_JSON}]}}}}"
echo "Patching cloudflared hostAliases: ${ALIASES[*]}"
kubectl --context "$CTX" patch deployment cloudflared -n cloudflare --type=merge -p "$PATCH"
kubectl --context "$CTX" rollout status deployment/cloudflared -n cloudflare --timeout=120s
echo "Done. Test: curl -sS https://ontology.yourbrain.tech/ | head"