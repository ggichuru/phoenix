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

## 2026-07-18 — funnel public-URL path, end-to-end against a real tailnet

**Host arch:** `aarch64`. **Auth:** a reusable+ephemeral tag'd key (revoked immediately
after the test). **Origin:** throwaway `nginx:alpine` on host `:38090`.

Both documented connection paths (tutorial Step 6) were exercised end-to-end, each with an
**external** fetch (from outside the host's network) returning the nginx **"Welcome to
nginx!"** page:

- **Case A — host-port app** (`funnel-sidecar.sh myapp host.docker.internal:38090`, origin
  published with `-p`): `sidecar -> origin: OK`, `Funnel on`, external fetch **200**.
  Confirms the `host.docker.internal:host-gateway` wiring.
- **Case B — container on a docker network** (`funnel-sidecar.sh cbdemo phoenixdemo-web:80
  --network phoenixdemo-net`, no host port published): `sidecar -> container: OK`,
  `Funnel on` proxying to the container name, external fetch served the page.

Each run was torn down cleanly (sidecar removed, ephemeral node auto-deprovisioned, minted
key revoked HTTP 200, temp state wiped).

### PROVEN (funnel)
- The product's SSH-safe sidecar funnel produces a **live, publicly-reachable HTTPS URL**
  end-to-end on a real tailnet, verified from an external vantage point — for **both** a
  host-port app and a container-on-a-network app.

### NOT YET PROVEN (honest gaps)
- **x86_64.** Only aarch64 has been run. Images used are multi-arch, but amd64 is
  unverified.
- **A physically separate host / VPS.** Runs were on the author's box (isolated project +
  clean config + a throwaway node), not a different machine.
- **`funnel-app.sh` (host-daemon path)** and the OAuth-mint auth branch were not exercised
  in this run (the sidecar path + pasted/minted-key branch were).
