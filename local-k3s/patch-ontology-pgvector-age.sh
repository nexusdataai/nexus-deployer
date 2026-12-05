#!/usr/bin/env bash
# Switch ontology-local pgvector to nexus-sre-postgres (pgvector + Apache AGE),
# wait for Postgres, ensure age extension, and reload enterprise_onto graph.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KO_DIR="$(cd "${SCRIPT_DIR}/../kube-operator" && pwd)"
SRE_POSTGRES_DIR="$(cd "${SCRIPT_DIR}/../../nexus-sre/postgres-image" && pwd)"
AGE_PG_IMAGE="${AGE_PG_IMAGE:-nexus-sre-postgres:latest}"
NAMESPACE="${ONTOLOGY_NAMESPACE:-ontology-local}"
KUBE_CONTEXT="${KUBE_CONTEXT:-local-cluster}"
export KUBECONFIG="${KUBECONFIG:-${SCRIPT_DIR}/../aws-login/.kube/config}"

kubectl=(kubectl --context "${KUBE_CONTEXT}" -n "${NAMESPACE}")

ensure_age_postgres_image() {
  if ! command -v docker >/dev/null 2>&1; then
    echo "docker required to build ${AGE_PG_IMAGE}" >&2
    exit 1
  fi
  if ! docker image inspect "${AGE_PG_IMAGE}" >/dev/null 2>&1; then
    echo "Building ${AGE_PG_IMAGE} (first build may take several minutes) ..."
    docker build -t "${AGE_PG_IMAGE}" "${SRE_POSTGRES_DIR}"
  fi
  if command -v k3s >/dev/null 2>&1; then
    echo "Importing ${AGE_PG_IMAGE} into K3s ..."
    if [ "$(id -u)" -eq 0 ]; then
      docker save "${AGE_PG_IMAGE}" | k3s ctr -n k8s.io images import -
    else
      docker save "${AGE_PG_IMAGE}" | sudo k3s ctr -n k8s.io images import -
    fi
  fi
}

echo "==> Ensuring AGE-enabled Postgres image"
ensure_age_postgres_image

echo "==> Patching pgvector StatefulSet image"
"${kubectl[@]}" patch statefulset pgvector --type=json -p="[
  {\"op\": \"replace\", \"path\": \"/spec/template/spec/containers/0/image\", \"value\": \"${AGE_PG_IMAGE}\"},
  {\"op\": \"replace\", \"path\": \"/spec/template/spec/containers/0/imagePullPolicy\", \"value\": \"IfNotPresent\"}
]" 2>/dev/null || {
  echo "pgvector StatefulSet not found in ${NAMESPACE} — apply NexusCapability postgres.image via operator" >&2
  exit 1
}

echo "==> Waiting for pgvector pod"
"${kubectl[@]}" rollout status statefulset/pgvector --timeout=300s

PG_POD="$("${kubectl[@]}" get pod -l app=pgvector -o jsonpath='{.items[0].metadata.name}')"
echo "==> Ensuring Apache AGE extension on ontology_cp"
"${kubectl[@]}" exec "${PG_POD}" -- psql -U nexus -d ontology_cp -v ON_ERROR_STOP=1 \
  -c "CREATE EXTENSION IF NOT EXISTS vector;" \
  -c "CREATE EXTENSION IF NOT EXISTS age;" >/dev/null

AGE_OK="$("${kubectl[@]}" exec "${PG_POD}" -- psql -U nexus -d ontology_cp -t -A \
  -c "SELECT extname FROM pg_extension WHERE extname='age';" | tr -d '[:space:]')"
if [ "${AGE_OK}" != "age" ]; then
  echo "Apache AGE extension missing after patch" >&2
  exit 1
fi
echo "Apache AGE extension OK"

echo "==> Ensuring enterprise_onto graph exists for ontology RAG"
"${kubectl[@]}" exec "${PG_POD}" -- psql -U nexus -d ontology_cp -v ON_ERROR_STOP=0 \
  -c "LOAD 'age'; SET search_path = ag_catalog, public; SELECT create_graph('enterprise_onto');" \
  >/dev/null 2>&1 || true

BACKEND="$("${kubectl[@]}" get deploy -l app.kubernetes.io/component=backend -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
if [ -z "${BACKEND}" ]; then
  BACKEND="ontology-local-backend"
fi

echo "==> Reloading enterprise_onto graph via ${BACKEND}"
"${kubectl[@]}" exec "deploy/${BACKEND}" -- python scripts/reload_enterprise_graph.py

echo "==> Done. Re-run RAG diagnostics in Control Plane."