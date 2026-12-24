#!/usr/bin/env bash
# Mirror prod-tunnel / yourbrain.live routes on nexus-stage-hostinger / yourbrain.tech.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZONE="${CLOUDFLARE_ZONE:-yourbrain.tech}"
HOSTS=(ontology simulator ai-engine sre revup)
FAIL=0
for h in "${HOSTS[@]}"; do
  echo "========== ${h}.${ZONE} =========="
  if CLOUDFLARE_ZONE="$ZONE" "${SCRIPT_DIR}/ensure-tunnel-hostname.sh" "$h"; then
  else
    FAIL=$((FAIL + 1))
  fi
done
if [[ "$FAIL" -gt 0 ]]; then
  echo "${FAIL} hostname(s) need attention (see above)." >&2
  exit 1
fi
echo "All ${#HOSTS[@]} hostnames OK on ${ZONE}."