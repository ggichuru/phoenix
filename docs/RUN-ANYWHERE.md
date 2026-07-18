# Run Phoenix on any host

Phoenix has no dependency on any specific machine. The core (monitoring + funnel) needs
only Docker and Tailscale, and every host-specific value lives in one `.env` file.

## The portability model

- **Identity is derived, never hardcoded.** The funnel scripts read your node's name and
  tailnet from `tailscale status` at runtime. Nothing is pinned to a particular host.
- **One config file.** Copy `.env.example` to `.env` and set at most two things:
  `TS_TAG` (your funnel ACL tag) and, optionally, `TS_TAILNET` (auto-detected if blank).
- **Secrets stay on the host.** Auth keys live in `secrets/` (git-ignored). Nothing
  leaves your tailnet.
- **No leaked identity.** `scripts/check-no-coupling.sh` is a gate that fails the build
  if any author-specific hostname, tailnet, path, or tag ever creeps into the tree.

## Stand it up on a new host

```bash
# 1. clone + bring up the local stack
git clone https://github.com/ggichuru/phoenix.git ~/phoenix && cd ~/phoenix
./setup.sh

# 2. join Tailscale (if not already)
curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up

# 3. configure + auth (see the tutorial for the console steps)
cp .env.example .env      # edit TS_TAG / TS_TAILNET
printf '%s' 'tskey-auth-...' > secrets/tailscale-authkey && chmod 600 secrets/tailscale-authkey

# 4. expose a service
./scripts/funnel-sidecar.sh myapp host.docker.internal:8080
```

Full detail — including the admin-console toggles — is in
[FUNNEL-TUTORIAL.md](FUNNEL-TUTORIAL.md).

## Architecture notes

- **amd64 and arm64** both work — the images used (Tailscale, Caddy, Uptime Kuma, ntfy)
  are multi-arch. See [PROOF.md](PROOF.md) for which architectures have actually been
  verified end-to-end.
- **Behind CGNAT / no public IP:** that's the normal case and exactly what Funnel is for.
- **The funnel `443/8443/10000` limit** is a Tailscale constraint, not ours — the
  single-origin proxy pattern (tutorial step 7) is how you host many services anyway.
