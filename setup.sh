#!/usr/bin/env bash
# setup.sh — bring up the slim Phoenix monitoring + landing stack.
# Idempotent: safe to re-run. Does NOT expose anything publicly — that's the
# funnel step (see docs/FUNNEL-TUTORIAL.md).
set -euo pipefail
cd "$(dirname "$0")"

for b in docker curl; do
  command -v "$b" >/dev/null || { echo "ERROR: missing required tool: $b"; exit 1; }
done
docker compose version >/dev/null 2>&1 || { echo "ERROR: need Docker Compose v2 (docker compose ...)"; exit 1; }

if [ ! -f .env ]; then
  cp .env.example .env
  echo "Created .env from template — review it (TS_TAG, TS_TAILNET) before funneling."
fi

command -v tailscale >/dev/null || \
  echo "note: Tailscale is not installed yet. Install it before funneling (docs/FUNNEL-TUTORIAL.md step 2)."

docker compose -f compose/docker-compose.yml up -d

echo
echo "Phoenix is up. Local dashboards:"
echo "  home  : http://localhost:8088"
echo "  kuma  : http://localhost:3001"
echo "  ntfy  : http://localhost:8080"
echo
echo "Next: follow docs/FUNNEL-TUTORIAL.md to give a service a public URL."
