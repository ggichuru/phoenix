# Proof log

Honest record of what has actually been exercised end-to-end. "Runs anywhere" claims in
the README are gated on this file.

## 2026-07-18 — slim stack, from a clean checkout

**Host arch:** `aarch64` (Linux). **Config:** fresh copy of `phoenix-dist/`, no `.env`,
empty `secrets/`. Stack brought up under a throwaway project on non-default ports.

| Service | Check | Result |
|---|---|---|
| homepage (Caddy → our `index.html`) | `GET /` | **HTTP 200**, page body contains `Phoenix` + the `funnel-sidecar.sh myapp` example |
| ntfy | `GET /v1/health` | **HTTP 200** `{"healthy":true}` |
| Uptime Kuma | `GET /` | **HTTP 302** (SPA redirect); container reports `(healthy)` |

**`setup.sh` fail-closed:** run inside a bare `ubuntu:24.04` container (no docker) →
`ERROR: missing required tool: docker`, exit 1. Correct fail-closed behavior on a host
missing prerequisites.

**Coupling gate:** `scripts/check-no-coupling.sh` → `OK: no coupling leaks.`

### PROVEN
- The monitoring + landing stack pulls, runs, and serves on **aarch64** from clean config.
- `setup.sh` preflight is correct (fails closed with a clear message).
- No author/host-specific identity in the tree.

### NOT YET PROVEN (honest gaps)
- **The funnel public-URL path** (`funnel-sidecar.sh` / `funnel-app.sh` producing a live
  `https://…ts.net` reachable from off-network). This requires a real Tailscale account,
  an auth key, and the admin-console Funnel + HTTPS toggles — human-gated. It has **not**
  been executed against a real tailnet in this product form.
- **x86_64.** Only aarch64 has been run. Images used are multi-arch, but amd64 is
  unverified.
- **A physically separate host / VPS.** The clean-checkout run was on the author's box
  (isolated project + clean config), not a different machine.

To close the funnel gap: follow `docs/FUNNEL-TUTORIAL.md` on a host with a Tailscale
account and capture the external `curl` of the printed URL here.
