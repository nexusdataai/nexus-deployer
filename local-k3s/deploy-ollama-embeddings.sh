#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KUBECONFIG="${KUBECONFIG:-${SCRIPT_DIR}/../aws-login/.kube/config}"
CTX="${KUBE_CONTEXT:-local-cluster}"

kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" apply -f "${SCRIPT_DIR}/ollama-embeddings.yaml"

echo "Waiting for ollama-embed rollout..."
kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n ontology-local rollout status deployment/ollama-embed --timeout=180s

echo "Pulling nomic-embed-text (may take a few minutes on first run)..."
kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n ontology-local exec deploy/ollama-embed -- ollama pull nomic-embed-text

echo "Pulling qwen2.5:3b-instruct for Copilot chat (first run may take several minutes)..."
kubectl --kubeconfig "$KUBECONFIG" --context "$CTX" -n ontology-local exec deploy/ollama-embed -- ollama pull qwen2.5:3b-instruct

"${SCRIPT_DIR}/patch-ontology-embedding-env.sh"
"${SCRIPT_DIR}/patch-ontology-ollama-chat-env.sh"

echo "Done. Verify from ontology pod:"
echo "  kubectl -n ontology-local exec deploy/ontology-local-backend -- python3 -c \"from src.services.control_plane.embedding_service import EmbeddingService; s=EmbeddingService(); print(len(s.embed_text('ping')))\""