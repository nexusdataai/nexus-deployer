#!/usr/bin/env bash
# Attach ontology-embedding-config to ontology-local-backend (idempotent).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KUBECONFIG="${KUBECONFIG:-${SCRIPT_DIR}/../aws-login/.kube/config}"
CTX="${KUBE_CONTEXT:-local-cluster}"
NS=ontology-local
DEP=ontology-local-backend
CM=ontology-embedding-config

kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" apply -f "${SCRIPT_DIR}/ontology-embedding-config.yaml"

if kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n "$NS" get deploy "$DEP" &>/dev/null; then
  kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n "$NS" patch deployment "$DEP" --type=json -p="[
    {\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/envFrom\",\"value\":[{\"configMapRef\":{\"name\":\"${CM}\"}}]}
  ]" 2>/dev/null || \
  kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n "$NS" patch deployment "$DEP" --type=json -p="[
    {\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/envFrom/-\",\"value\":{\"configMapRef\":{\"name\":\"${CM}\"}}}
  ]" 2>/dev/null || true
  echo "Patched ${DEP} with ConfigMap ${CM} (rollout may restart the pod)."
else
  echo "Deployment ${DEP} not found in ${NS}; apply ontology capability first."
fi