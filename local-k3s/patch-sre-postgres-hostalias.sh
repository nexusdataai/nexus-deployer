#!/usr/bin/env bash
# asyncpg + *.cluster.local can mis-resolve; pin pgvector for nexus-sre-backend.
set -euo pipefail
export KUBECONFIG="${KUBECONFIG:-/opt/mycode/nexus/nexus-deployer/aws-login/.kube/config}"
CTX="${KUBE_CONTEXT:-local-cluster}"
PGIP=$(kubectl --context "$CTX" -n nexus-local get svc pgvector-svc -o jsonpath='{.spec.clusterIP}')
HOST=pgvector-svc.nexus-local.svc.cluster.local
PATCH=$(python3 -c "import json; print(json.dumps({'spec':{'template':{'spec':{
  'hostAliases':[{'ip':'${PGIP}','hostnames':['${HOST}']}],
}}}}))")
kubectl --context "$CTX" -n nexus-sre-local patch deployment nexus-sre-backend --type=merge -p "$PATCH"
kubectl --context "$CTX" -n nexus-sre-local set env deploy/nexus-sre-backend \
  NEXUS_DB_DSN="postgresql+asyncpg://nexus:nexus@${HOST}:5432/nexus_sre"
kubectl --context "$CTX" -n nexus-sre-local rollout status deployment/nexus-sre-backend --timeout=120s
echo "SRE postgres hostAlias ${HOST} -> ${PGIP}"