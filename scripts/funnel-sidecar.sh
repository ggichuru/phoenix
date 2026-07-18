#!/usr/bin/env bash
# funnel-sidecar.sh — publicly expose a local app via a DEDICATED Tailscale node
# in its own container (own tailscaled). Recovery = `docker restart` — it NEVER
# touches the host's tailscaled, so host tailnet SSH is never dropped. This is
# the SSH-safe, stable alternative to funnel-app.sh (which uses the host daemon).
#
#   funnel-sidecar.sh <name> <target-host:port> [--network <docker-net>] [--port <p>]
#   funnel-sidecar.sh list
#   funnel-sidecar.sh off <name>
#
# The target must be reachable FROM THE SIDECAR CONTAINER:
#   • a host port published with -p (0.0.0.0):  host.docker.internal:8080
#   • a container on a docker network:          <container>:<port> --network <net>
# Example:
#   funnel-sidecar.sh myapp   host.docker.internal:8080
#   funnel-sidecar.sh myapp   myapp-web:3000  --network my-net
# Result URL: https://<name>-fe.<tailnet>   (stable across restarts)
set -euo pipefail

# --- config (all overridable via .env / environment) ---
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
[ -f "$ROOT/.env" ] && set -a && . "$ROOT/.env" && set +a
SECRETS="${FUNNEL_SECRETS_DIR:-$ROOT/secrets}"
CFGDIR="${FUNNEL_CONFIG_DIR:-$ROOT/sidecar-configs}"
TS_TAG="${TS_TAG:-tag:phoenix}"
TAILNET="${TS_TAILNET:-$(tailscale status --json 2>/dev/null \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["MagicDNSSuffix"])' 2>/dev/null || true)}"
KEYFILE="$SECRETS/tailscale-authkey"
OAUTH_ENV="$SECRETS/tailscale-oauth.env"
mkdir -p "$SECRETS" "$CFGDIR"

resolve_authkey() {
  # 1) user pasted a reusable+ephemeral key (easy path — one admin-console step)
  if [ -s "$KEYFILE" ]; then cat "$KEYFILE"; return 0; fi
  # 2) OAuth client -> mint an ephemeral reusable key tagged $TS_TAG (advanced, auto-rotates)
  if [ -f "$OAUTH_ENV" ]; then
    set -a; . "$OAUTH_ENV"; set +a
    local tok
    tok=$(curl -s -d "client_id=$TS_OAUTH_CLIENT_ID" -d "client_secret=$TS_OAUTH_CLIENT_SECRET" \
      https://api.tailscale.com/api/v2/oauth/token \
      | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')
    curl -s -X POST -H "Authorization: Bearer $tok" -H "Content-Type: application/json" \
      -d "{\"capabilities\":{\"devices\":{\"create\":{\"reusable\":true,\"ephemeral\":true,\"preauthorized\":true,\"tags\":[\"$TS_TAG\"]}}}}" \
      'https://api.tailscale.com/api/v2/tailnet/-/keys' \
      | python3 -c 'import sys,json;print(json.load(sys.stdin)["key"])'
    return 0
  fi
  echo "ERROR: no Tailscale auth. Paste a reusable+ephemeral authkey into" >&2
  echo "       $KEYFILE   (or add an OAuth client at $OAUTH_ENV)." >&2
  echo "       See docs/FUNNEL-TUTORIAL.md step 4." >&2
  return 1
}

case "${1:-}" in
  list)
    echo "== funnel sidecars =="
    docker ps -a --filter name=-tailscale-sidecar --format '{{.Names}}\t{{.Status}}' | sed 's/-tailscale-sidecar//'
    exit 0 ;;
  off)
    n="${2:?name}"; docker rm -f "${n}-tailscale-sidecar" 2>/dev/null && echo "removed ${n} sidecar"; exit 0 ;;
esac

NAME="${1:?usage: funnel-sidecar.sh <name> <host:port> [--network <net>] [--port <p>]}"
TARGET="${2:?target host:port}"; shift 2
NET=""; PORT=443
while [ $# -gt 0 ]; do case "$1" in --network) NET="$2"; shift 2;; --port) PORT="$2"; shift 2;; *) shift;; esac; done

[ -n "$TAILNET" ] || { echo "ERROR: set TS_TAILNET in .env (could not auto-detect from tailscale)"; exit 1; }

AUTHKEY="$(resolve_authkey)" || exit 1

cat > "$CFGDIR/${NAME}.json" <<JSON
{"TCP":{"$PORT":{"HTTPS":true}},"Web":{"\${TS_CERT_DOMAIN}:$PORT":{"Handlers":{"/":{"Proxy":"http://$TARGET"}}}},"AllowFunnel":{"\${TS_CERT_DOMAIN}:$PORT":true}}
JSON

docker rm -f "${NAME}-tailscale-sidecar" 2>/dev/null || true
docker run -d --name "${NAME}-tailscale-sidecar" --hostname "${NAME}-fe" \
  ${NET:+--network "$NET"} --restart unless-stopped \
  --add-host=host.docker.internal:host-gateway \
  --cap-add NET_ADMIN --cap-add NET_RAW --device /dev/net/tun \
  -v "${NAME}-ts-state:/var/lib/tailscale" \
  -v "$CFGDIR/${NAME}.json:/config/serve.json:ro" \
  -e TS_AUTHKEY="$AUTHKEY" -e TS_HOSTNAME="${NAME}-fe" -e TS_STATE_DIR=/var/lib/tailscale \
  -e TS_USERSPACE=false -e TS_ACCEPT_DNS=false -e TS_SERVE_CONFIG=/config/serve.json \
  tailscale/tailscale:stable >/dev/null
echo "[sidecar] ${NAME}-fe joining tailnet + funneling http://$TARGET ..."
for i in $(seq 1 20); do
  docker exec "${NAME}-tailscale-sidecar" tailscale funnel status 2>/dev/null | grep -q "Funnel on" && break; sleep 3
done
echo "[sidecar] URL: https://${NAME}-fe.${TAILNET}"
echo "[sidecar] recover anytime with:  docker restart ${NAME}-tailscale-sidecar   (does NOT drop host SSH)"
