# Put your service on the public internet — the Phoenix funnel tutorial

Zero to a public HTTPS URL in about 15 minutes. Every step is a real command you
can paste. No port-forwarding, no static IP, and it works even behind CGNAT (the
carrier-grade NAT most home/mobile ISPs put you behind).

## What you'll have at the end

A service running on your Linux host, reachable from anywhere at a URL like:

```
https://myapp-fe.your-tailnet.ts.net
```

## What Tailscale Funnel is (30 seconds)

Tailscale builds a private network (a "tailnet") between your devices. **Funnel**
is the feature that takes one service on one of your tailnet nodes and publishes it
to the *public* internet over HTTPS — Tailscale terminates TLS and relays traffic in,
so you never open a firewall port or expose your IP. That's why it works behind CGNAT.

Funnel has one quirk worth knowing up front: **each node gets only 3 public ports —
443, 8443, 10000 — and HTTPS only.** Phoenix gives you two ways to work with that
(see steps 5 and 7).

---

## What you need

- A **Linux host** (any distro with `systemd` + Docker — a VPS, a Pi, a mini-PC, a workstation).
- **Docker + Docker Compose v2** (`docker compose version` should print something).
- A **free Tailscale account** — https://login.tailscale.com/start.
- This repo cloned on the host:
  ```bash
  git clone https://github.com/ggichuru/phoenix.git ~/phoenix
  cd ~/phoenix
  ./setup.sh        # brings up the local monitoring + landing stack
  ```

---

## Step 1 — Install Tailscale and join your tailnet

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

Follow the printed login URL to authenticate the machine. Confirm it joined:

```bash
tailscale status
```

You should see this host listed. Note the tailnet suffix in the output (something
like `tailXXXX.ts.net`) — that's your `<your-tailnet>`.

---

## Step 2 — Turn on Funnel + HTTPS for your tailnet

These are one-time toggles in the Tailscale **admin console** (https://login.tailscale.com/admin).

1. **DNS → enable MagicDNS.**
2. **DNS → enable HTTPS Certificates.** (Funnel is HTTPS-only; this lets your nodes get certs.)
3. **DNS → Funnel:** make sure Funnel is available for your tailnet (it is, by default, on the free plan).

That's all most people need. If your funnel node is **tagged** (Phoenix tags sidecar
nodes with `tag:phoenix` — see step 4), do the extra one-time ACL grant in step 7's
note, or run `./scripts/funnel-app.sh enable-acl`.

---

## Step 3 — Configure Phoenix

```bash
cp .env.example .env   # setup.sh already did this if you ran it
```

Open `.env` and set:

- `TS_TAG` — the ACL tag Phoenix gives funnel nodes. Default `tag:phoenix` is fine;
  just make sure it exists in your ACL (step 4).
- `TS_TAILNET` — leave blank to auto-detect, or paste your `tailXXXX.ts.net`.

---

## Step 4 — Get your Tailscale auth (the easy way)

The SSH-safe funnel path (step 5) runs each service as its own little Tailscale node
inside a container, so it needs an **auth key** to join your tailnet.

**Easy path — a reusable auth key (one console step):**

1. Admin console → **Settings → Keys → Generate auth key**.
2. Check **Reusable** and **Ephemeral**. Under **Tags**, add `tag:phoenix`
   (create the tag first if prompted: **Access Controls**, add to `tagOwners`, e.g.
   `"tag:phoenix": ["autogroup:admin"]`).
3. Copy the key (starts `tskey-auth-…`) and paste it into a file:
   ```bash
   printf '%s' 'tskey-auth-XXXXXXXX' > secrets/tailscale-authkey
   chmod 600 secrets/tailscale-authkey
   ```

That's it — Phoenix reads that file automatically.

> **Advanced path — an OAuth client (auto-rotating keys).** If you'd rather not paste
> a long-lived key, create an OAuth client (Settings → OAuth clients, scope
> `devices:core` with tag `tag:phoenix`) and drop it in `secrets/tailscale-oauth.env`:
> ```
> TS_OAUTH_CLIENT_ID=...
> TS_OAUTH_CLIENT_SECRET=...
> ```
> Phoenix mints a fresh ephemeral key per deploy. If both files exist, the pasted
> key wins.

---

## Step 5 — Expose your first service (SSH-safe)

Say you have something listening on host port 8080 (if not, start a throwaway one:
`docker run -d -p 8080:80 nginx` — `-p` publishes it on `0.0.0.0:8080`). Expose it:

```bash
./scripts/funnel-sidecar.sh myapp host.docker.internal:8080
```

> **Pick the target the sidecar can actually reach.** The sidecar runs in its own
> container, so `127.0.0.1` would mean *itself*, not your host. Two working forms:
> - **Host port** (published with `-p`, i.e. bound to `0.0.0.0`): use
>   `host.docker.internal:<port>` (Phoenix wires the host gateway in for you).
> - **A container on a docker network:** put the sidecar on the same network and target
>   the container name — `funnel-sidecar.sh myapp myapp-web:3000 --network my-net`.

It prints your public URL:

```
[sidecar] URL: https://myapp-fe.your-tailnet.ts.net
[sidecar] recover anytime with:  docker restart myapp-tailscale-sidecar   (does NOT drop host SSH)
```

**Why "SSH-safe"?** This path runs a dedicated `tailscale/tailscale` container that
joins your tailnet as its own node (`myapp-fe`) and funnels on 443. It **never touches
your host's tailscaled**, so a bad funnel can never knock you off your own SSH session.
Recovery is just `docker restart`. This is the recommended default.

List and tear down your sidecars:

```bash
./scripts/funnel-sidecar.sh list
./scripts/funnel-sidecar.sh off myapp
```

---

## Step 6 — Verify from the outside

This is the real proof — check it from a network that is **not** your host's:

- On your **phone with Wi-Fi off** (cellular), open `https://myapp-fe.your-tailnet.ts.net`.
- Or from another machine:
  ```bash
  curl -sSI https://myapp-fe.your-tailnet.ts.net | head -1
  ```
  Expect `HTTP/2 200` (or your app's normal status — a `401/403` means the funnel
  works and your app's own auth answered).

If the cert isn't ready yet you may get a TLS error for a minute — see Troubleshooting.

---

## Step 7 — Expose many services without burning your 3 slots

You only get 3 public ports per node. Instead of spending one per service, funnel
**one** port at a reverse proxy that path-routes to everything. Phoenix ships a
`Caddyfile.example` for exactly this:

```bash
cp compose/caddy/Caddyfile.example compose/caddy/Caddyfile
# edit the routes, then run caddy listening on :8081 (host package or a container)
./scripts/funnel-app.sh 8081 --port 443
```

Now everything is public under one URL:

```
https://<this-node>.<your-tailnet>.ts.net/kuma/
https://<this-node>.<your-tailnet>.ts.net/ntfy/
```

`funnel-app.sh` uses the **host** Tailscale daemon (not a sidecar), so it's the right
tool for this single front-door proxy. Manage it:

```bash
./scripts/funnel-app.sh list        # show the 3 slots and what's on them
./scripts/funnel-app.sh off 443     # tear the front door down
```

> **Tagged-node note:** if this host is tagged, the default ACL excludes it from Funnel
> and `tailscale funnel` will hang. Fix it once:
> ```bash
> ./scripts/funnel-app.sh enable-acl
> ```
> (needs the OAuth client from step 4; it adds your tag to the `funnel` nodeAttr and
> backs up your ACL first.)

---

## Step 8 — Keep it alive across reboots and blips

Install the watchdog that restarts a dead sidecar (SSH-safe — it only ever
`docker restart`s a sidecar, never the host daemon):

```bash
sudo cp systemd/phoenix-sidecar-watchdog.service.example /etc/systemd/system/phoenix-sidecar-watchdog.service
sudo cp systemd/phoenix-sidecar-watchdog.timer.example   /etc/systemd/system/phoenix-sidecar-watchdog.timer
# edit WorkingDirectory in the .service to your clone path, then:
sudo systemctl daemon-reload
sudo systemctl enable --now phoenix-sidecar-watchdog.timer
```

---

## Troubleshooting

**TLS / "certificate" error for the first minute.** Tailscale provisions the HTTPS cert
on first request — wait 30–60s and retry. Confirm HTTPS Certificates is enabled (step 2).

**`tailscale funnel` hangs / "list of allowed nodes … does not include the one you are using".**
Your node is tagged and excluded from the default Funnel grant. Run
`./scripts/funnel-app.sh enable-acl` once, or add the tag to the `funnel` nodeAttr in
your ACL by hand.

**"Funnel not available / not enabled".** Re-check the admin-console toggles in step 2
(MagicDNS + HTTPS Certificates), and that your plan allows Funnel (the free plan does).

**Sidecar won't join the tailnet.** Almost always a bad/expired auth key or a tag
mismatch: the key's tag must equal your `TS_TAG`. Regenerate the key (step 4) and
re-run the funnel command. Check the container: `docker logs myapp-tailscale-sidecar`.

**It works from the host but not from my phone.** A host usually can't reach its own
funnel (hairpin). Always test from a different network — that's the whole point of step 6.

**Slow first byte over cellular.** Funnel relays through Tailscale's DERP servers; if the
nearest DERP is far from you, expect some added latency. Normal, not a fault.

**Tear everything down.** `./scripts/funnel-sidecar.sh off <name>` per service, and
`./scripts/funnel-app.sh off <port>` for the host-daemon front door.
