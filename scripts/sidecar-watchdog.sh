#!/usr/bin/env bash
# sidecar-watchdog.sh — SSH-SAFE auto-healer for funnel sidecars.
# Auto-discovers every *-tailscale-sidecar container, probes its PUBLIC funnel
# URL from OUTSIDE (resolving the public IP via a public DNS server so the box
# doesn't hairpin its own funnel), and on K consecutive failures runs
# `docker restart <sidecar>`. It NEVER touches the host tailscaled, so host SSH
# is never dropped. Local guard: only acts when the sidecar's own tailscaled is
# Running, and honours a per-sidecar cooldown so it can't storm.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
[ -f "$ROOT/.env" ] && set -a && . "$ROOT/.env" && set +a
TAILNET="${TS_TAILNET:-$(tailscale status --json 2>/dev/null \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["MagicDNSSuffix"])' 2>/dev/null || true)}"
CFGDIR="${FUNNEL_CONFIG_DIR:-$ROOT/sidecar-configs}"
STATE="${WATCHDOG_STATE:-/var/lib/sidecar-watchdog}"; mkdir -p "$STATE" 2>/dev/null || STATE=/tmp/sidecar-watchdog; mkdir -p "$STATE"
MAX_FAILS="${MAX_FAILS:-2}"; COOLDOWN="${COOLDOWN:-300}"
NTFY_URL="${NTFY_URL:-}"
log(){ logger -t sidecar-watchdog "$*" 2>/dev/null || true; echo "$(date -Is) $*"; }

[ -n "$TAILNET" ] || { log "no tailnet resolved (set TS_TAILNET) — nothing to probe"; exit 0; }

probe_public(){  # 0 = reachable, 1 = down, 2 = unknown (probe itself failed)
  local host="$1" ip code
  ip="$(dig +short @1.1.1.1 "$host" 2>/dev/null | tail -n1)"
  [ -n "$ip" ] || ip="$(dig +short @8.8.8.8 "$host" 2>/dev/null | tail -n1)"
  [ -n "$ip" ] || return 2
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 \
    --resolve "${host}:443:${ip}" "https://${host}/" 2>/dev/null || echo 000)"
  case "$code" in
    2??|3??|401|403) return 0 ;;   # reached the app (401/403 = its own auth) = funnel up
    000)             return 1 ;;   # connection failed = funnel down
    *)               return 2 ;;   # 5xx etc. — inconclusive
  esac
}

for c in $(docker ps -a --filter name=-tailscale-sidecar --format '{{.Names}}'); do
  name="${c%-tailscale-sidecar}"
  [ -f "$CFGDIR/${name}.json" ] || continue
  running="$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)"
  if [ "$running" != "true" ]; then log "$name: container not running -> docker start"; docker start "$c" >/dev/null 2>&1; continue; fi
  backend="$(docker exec "$c" tailscale status --json 2>/dev/null | python3 -c 'import sys,json;print(json.load(sys.stdin).get("BackendState",""))' 2>/dev/null)"
  [ "$backend" != "Running" ] && { log "$name: tailscaled state=$backend (not Running) — restart=unless-stopped will recover; skipping"; continue; }

  probe_public "${name}-fe.${TAILNET}"; rc=$?
  ff="$STATE/${name}.fails"
  if [ "$rc" = "0" ]; then rm -f "$ff"; continue; fi
  if [ "$rc" = "2" ]; then log "$name: external probe inconclusive — skipping"; continue; fi
  # rc=1: publicly DOWN
  fails=$(( $(cat "$ff" 2>/dev/null || echo 0) + 1 )); echo "$fails" > "$ff"
  log "$name: PUBLIC funnel DOWN ($fails/$MAX_FAILS) at https://${name}-fe.${TAILNET}/"
  [ "$fails" -lt "$MAX_FAILS" ] && continue
  lr="$STATE/${name}.last_restart"; now=$(date +%s); last=$(cat "$lr" 2>/dev/null || echo 0)
  if [ $(( now - last )) -lt "$COOLDOWN" ]; then log "$name: in cooldown ($(( now-last ))s<${COOLDOWN}s)"; continue; fi
  log "$name: docker restart ${c} (SSH-safe funnel heal)"; docker restart "$c" >/dev/null 2>&1
  echo "$now" > "$lr"; rm -f "$ff"
  [ -n "$NTFY_URL" ] && curl -s -H "Title: sidecar-watchdog" -d "restarted ${name} funnel sidecar (public path was down)" "$NTFY_URL" >/dev/null 2>&1 || true
done
