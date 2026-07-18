#!/usr/bin/env bash
# funnel-app.sh — expose ANY local app/service to the public internet via
# Tailscale Funnel, in one command. Portable across hosts on the tailnet.
#
# The public URL is ALWAYS  https://<this-node>.<tailnet>.ts.net[:PORT]
# (Funnel cannot do a vanity domain — that's Cloudflare Tunnel + owned domain.)
#
#   ./funnel-app.sh 3200                     # auto-pick a free funnel port → whole app public
#   ./funnel-app.sh 8080 --port 443          # force the bare-URL front door (no :port suffix)
#   ./funnel-app.sh 3200 --path /api/v1/health  # also verify a backend route through the funnel
#   ./funnel-app.sh list                     # show the 3 funnel slots + what's on them
#   ./funnel-app.sh off 10000                # tear a funnel down
#   ./funnel-app.sh enable-acl               # one-time: grant this node's tag funnel rights
#
# HARD LIMITS you must know (Funnel, not our choice):
#   • Only 3 public ports exist per node: 443, 8443, 10000. HTTPS only.
#   • Hostname is fixed to the tailnet (no vanity name; renaming the node
#     breaks every existing serve/funnel URL).
#   • Need >3 public apps, or path-based routing like /kuma, /ntfy?
#     Don't burn slots — funnel ONE port (443) at a reverse proxy (Caddy)
#     that path-routes to each app. See docs/FUNNEL-TUTORIAL.md.
#
# Requires: tailscale (as this node). enable-acl also needs an OAuth client
# at secrets/tailscale-oauth.env (see docs/FUNNEL-TUTORIAL.md).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
[ -f "$ROOT/.env" ] && set -a && . "$ROOT/.env" && set +a

FUNNEL_PORTS=(443 8443 10000)          # the only ports Funnel allows
# Auto-pick preference: leave 443 (the shareable bare URL) for last so a
# throwaway app doesn't grab the front door.
PICK_ORDER=(10000 8443 443)
OAUTH_ENV="${TS_OAUTH_ENV:-$ROOT/secrets/tailscale-oauth.env}"
SECRETS_DIR="$(dirname "$OAUTH_ENV")"

die() { echo "[funnel] ERROR: $*" >&2; exit 1; }
command -v tailscale >/dev/null || die "tailscale not installed"

# ── node identity (portable: derive, never hardcode) ─────────────────────
node_json() { tailscale status --json 2>/dev/null; }
DNS_NAME="$(node_json | python3 -c "import json,sys;print(json.load(sys.stdin)['Self']['DNSName'].rstrip('.'))" 2>/dev/null || true)"
NODE_TAG="$(node_json  | python3 -c "import json,sys;t=json.load(sys.stdin)['Self'].get('Tags') or [];print(t[0] if t else '')" 2>/dev/null || true)"
[ -n "$DNS_NAME" ] || die "cannot resolve this node's DNS name — is tailscaled up?"

# ── which of the 3 funnel ports are occupied (by serve OR funnel) ────────
occupied_ports() {
  tailscale serve status --json 2>/dev/null | python3 -c "
import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
print(' '.join((d.get('TCP') or {}).keys()))
" 2>/dev/null
}
port_free() { ! grep -qw "$1" <<<"$(occupied_ports)"; }

# ports actually exposed to the internet (from AllowFunnel, keyed host:port)
public_ports() {
  tailscale serve status --json 2>/dev/null | python3 -c "
import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
print(' '.join(k.rsplit(':',1)[-1] for k in (d.get('AllowFunnel') or {}).keys()))
" 2>/dev/null
}

pick_free_port() {
  local occ; occ="$(occupied_ports)"
  for p in "${PICK_ORDER[@]}"; do grep -qw "$p" <<<"$occ" || { echo "$p"; return 0; }; done
  return 1
}

# ── enable-acl: add this node's tag to the funnel nodeAttr (one-time) ─────
# Default ACL grants `funnel` only to autogroup:member (user-owned devices);
# a TAGGED node (your funnel tag) is excluded → `tailscale funnel` hangs with
# "list of allowed nodes ... does not include the one you are using".
enable_acl() {
  [ -n "$NODE_TAG" ] || die "this node is untagged; funnel already covers autogroup:member — no ACL change needed"
  [ -f "$OAUTH_ENV" ] || die "OAuth client not found at $OAUTH_ENV"
  # shellcheck disable=SC1090
  set -a; source "$OAUTH_ENV"; set +a
  local CID="${TS_OAUTH_CLIENT_ID:-}" CSEC="${TS_OAUTH_CLIENT_SECRET:-}"
  local TNET="${TS_TAILNET:-${DNS_NAME#*.}}"          # tailnet = everything after node name
  [ -n "$CID" ] && [ -n "$CSEC" ] || die "TS_OAUTH_CLIENT_ID/SECRET missing in $OAUTH_ENV"
  local TOK; TOK="$(curl -s -u "$CID:$CSEC" -d grant_type=client_credentials \
      https://api.tailscale.com/api/v2/oauth/token | python3 -c 'import json,sys;print(json.load(sys.stdin).get("access_token",""))')"
  [ -n "$TOK" ] || die "OAuth token fetch failed"
  local TS BK NEW; TS="$(date +%Y%m%d-%H%M%S)"
  BK="$SECRETS_DIR/tailscale-acl-backup-$TS.hujson"; NEW="$SECRETS_DIR/tailscale-acl-funnel-$TS.hujson"
  curl -s -H "Authorization: Bearer $TOK" -H "Accept: application/hujson" \
      "https://api.tailscale.com/api/v2/tailnet/$TNET/acl" -o "$BK"
  echo "[funnel] live ACL backed up → $BK"
  local status
  status="$(python3 - "$BK" "$NEW" "$NODE_TAG" <<'PY'
import sys,re
src=open(sys.argv[1]).read(); tag=sys.argv[3]
# add tag to whichever target precedes attr ["funnel"]
m=re.search(r'("target":\s*\[)([^\]]*)(\],\s*\n\s*"attr":\s*\["funnel"\])',src)
if not m: sys.stderr.write("could not locate funnel nodeAttr block\n"); sys.exit(2)
if tag in m.group(2): print("UNCHANGED"); sys.exit(0)
new=src[:m.start()]+m.group(1)+m.group(2).rstrip().rstrip(',')+f', "{tag}"'+m.group(3)+src[m.end():]
open(sys.argv[2],'w').write(new); print("CHANGED")
PY
)" || die "could not locate funnel nodeAttr block in ACL"
  if [ "$status" = "UNCHANGED" ]; then
    echo "[funnel] $NODE_TAG already in funnel nodeAttr — nothing to push"; return 0
  fi
  echo "[funnel] pushing ACL: $NODE_TAG added to funnel nodeAttr"
  local CODE; CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
      -H "Authorization: Bearer $TOK" -H "Content-Type: application/hujson" \
      --data-binary @"$NEW" "https://api.tailscale.com/api/v2/tailnet/$TNET/acl")"
  [ "$CODE" = "200" ] || die "ACL push failed (HTTP $CODE) — backup at $BK"
  echo "[funnel] ACL updated (HTTP 200)"
}

# ── verify the funnel is actually PUBLIC, not just mounted ───────────────
verify() {
  local url="$1" api="${2:-}"
  local code; code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$url/" || echo 000)"
  echo "[funnel] frontend  $url/ → HTTP $code"
  [ "$code" = "200" ] || echo "[funnel] ⚠ root not 200 — check the app is up on the local port"
  if [ -n "$api" ]; then
    local acode; acode="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$url$api" || echo 000)"
    echo "[funnel] backend   $url$api → HTTP $acode"
  fi
}

cmd_list() {
  echo "Node: $DNS_NAME   Tag: ${NODE_TAG:-<none>}"
  echo "Funnel slots (only these 3 ports can be public):"
  local occ pub; occ="$(occupied_ports)"; pub="$(public_ports)"
  for p in "${FUNNEL_PORTS[@]}"; do
    if grep -qw "$p" <<<"$occ"; then
      local tgt vis
      tgt="$(tailscale serve status --json 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin); w=(d.get('Web') or {})
for k,v in w.items():
    if k.rsplit(':',1)[-1]=='$p':
        for h in (v.get('Handlers') or {}).values(): print(h.get('Proxy','')); break
" 2>/dev/null | head -1)"
      grep -qw "$p" <<<"$pub" && vis="PUBLIC" || vis="tailnet-only"
      printf "  :%-5s  BUSY  (%-12s)  %s\n" "$p" "$vis" "${tgt:-—}"
    else
      printf "  :%-5s  FREE\n" "$p"
    fi
  done
  echo
  echo "Need more than 3, or path routes (/cto-brain, /scope)? Funnel ONE port"
  echo "at a Caddy reverse-proxy that path-routes — see the ingress reference."
}

cmd_off() {
  local p="${1:?usage: funnel-app.sh off <port>}"
  sudo tailscale funnel --https="$p" off && echo "[funnel] :$p funnel removed"
}

cmd_expose() {
  local local_port="$1"; shift
  local force_port="" api_path="" name="" dry=0
  while [ $# -gt 0 ]; do case "$1" in
    --port) force_port="$2"; shift 2;;
    --path) api_path="$2"; shift 2;;
    --name) name="$2"; shift 2;;
    --dry-run) dry=1; shift;;
    *) die "unknown option: $1";;
  esac; done
  [[ "$local_port" =~ ^[0-9]+$ ]] || die "first arg must be a local port number"

  # sanity: is anything listening locally?
  if ! curl -s -o /dev/null --max-time 5 "http://127.0.0.1:$local_port/" 2>/dev/null; then
    echo "[funnel] ⚠ nothing answered on http://127.0.0.1:$local_port — continuing anyway"
  fi

  local pub_port="$force_port"
  if [ -z "$pub_port" ]; then
    pub_port="$(pick_free_port)" || die "all 3 funnel ports busy (443/8443/10000). Free one with 'off', or use the Caddy path-routing pattern."
  else
    [[ " ${FUNNEL_PORTS[*]} " == *" $pub_port "* ]] || die "port $pub_port is not funnel-eligible (must be 443, 8443, or 10000)"
    port_free "$pub_port" || echo "[funnel] ⚠ :$pub_port already in use — funnel will replace its current binding"
  fi

  local url="https://$DNS_NAME"; [ "$pub_port" = "443" ] || url="$url:$pub_port"
  echo "[funnel] ${name:+$name → }exposing localhost:$local_port publicly at $url"
  [ "$dry" = "1" ] && { echo "[funnel] --dry-run: would run: tailscale funnel --bg --https=$pub_port http://127.0.0.1:$local_port"; exit 0; }

  # try; if the node's tag isn't funnel-allowed, self-heal the ACL and retry
  local out; out="$(timeout 30 sudo tailscale funnel --bg --https="$pub_port" "http://127.0.0.1:$local_port" 2>&1 || true)"
  if grep -qi "does not include the one you are using\|Funnel is not enabled" <<<"$out"; then
    echo "[funnel] node not yet funnel-allowed — enabling ACL (one-time)…"
    enable_acl
    sleep 2
    out="$(timeout 30 sudo tailscale funnel --bg --https="$pub_port" "http://127.0.0.1:$local_port" 2>&1 || true)"
  fi
  grep -qi "Available on the internet\|Funnel started" <<<"$out" || { echo "$out"; die "funnel did not start"; }
  echo "[funnel] ✓ funnel up"
  sleep 2
  verify "$url" "$api_path"
  echo
  echo "[funnel] SHARE THIS URL:  $url"
  [ "$pub_port" = "443" ] || echo "[funnel] (tip: --port 443 gives the clean no-:port URL, if the front door is free)"
}

case "${1:-}" in
  ""|-h|--help) grep '^#' "$0" | grep -v '^#!' | sed 's/^# \{0,1\}//'; exit 0;;
  list)        cmd_list;;
  off)         shift; cmd_off "$@";;
  enable-acl)  enable_acl;;
  *)           cmd_expose "$@";;
esac
