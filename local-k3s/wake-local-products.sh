#!/usr/bin/env bash
# Scale Nexus product deployments back to 1 on local-cluster (they are often at 0 when idle).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KUBECONFIG="${KUBECONFIG:-${SCRIPT_DIR}/../aws-login/.kube/config}"
CTX="${KUBE_CONTEXT:-local-cluster}"
kubectl=(kubectl --kubeconfig "$KUBECONFIG" --context "$CTX")

scale_ns() {
  local ns=$1
  shift
  if "${kubectl[@]}" get ns "$ns" &>/dev/null; then
    "${kubectl[@]}" -n "$ns" scale deploy "$@" --replicas=1
    echo "Scaled $ns: $*"
  fi
}

scale_ns ontology-local \
  deploy/ontology-local-backend deploy/ontology-local-frontend deploy/ollama-embed
scale_ns simulator-local \
  deploy/simulator-local-backend deploy/simulator-local-frontend
scale_ns ai-engine-local \
  deploy/ai-engine-local-backend deploy/ai-engine-local-frontend deploy/ai-engine-local-job-worker

echo "Waiting for frontends..."
"${kubectl[@]}" -n ontology-local rollout status deploy/ontology-local-frontend --timeout=300s
"${kubectl[@]}" -n simulator-local rollout status deploy/simulator-local-frontend --timeout=300s
"${kubectl[@]}" -n ai-engine-local rollout status deploy/ai-engine-local-frontend --timeout=300s

echo ""
echo "NodePorts (on this node):"
echo "  Ontology UI/API:  30809 / 30801"
echo "  Simulator UI/API: 30810 / 30802"
echo "  AI Engine UI/API: 30808 / 30800"
echo "Public (Cloudflare tunnel): ontology|simulator|ai-engine.yourbrain.live (.tech if configured)"
echo "Wake complete."