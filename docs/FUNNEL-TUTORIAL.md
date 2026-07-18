# Put your service on the public internet — the Phoenix funnel tutorial

Go from nothing to a public HTTPS URL in about 15 minutes. Every step is a real command
or a specific click. No port-forwarding, no static IP — and it works even behind CGNAT
(the carrier-grade NAT most home and mobile ISPs put you behind).

**What you'll have at the end:** a service on your Linux host, reachable from anywhere at

```
https://myapp-fe.your-tailnet.ts.net
```

---

## How it works (read this once — 30 seconds)

Tailscale builds a private network (a "tailnet") between your machines. **Funnel** is the
Tailscale feature that takes one service on one tailnet node and publishes it to the
*public* internet over HTTPS: Tailscale terminates TLS and relays traffic inward, so you
never open a firewall port or expose your IP. That's why it works behind CGNAT.

Two things about Funnel to know up front:

1. **Only 3 public ports exist per node — 443, 8443, 10000 — HTTPS only.** Step 7 shows
   how to host many services anyway.
2. **Tagged nodes must be granted Funnel in your ACL.** Phoenix's recommended path runs
   each service as its own *tagged* node, so **Step 3 (grant Funnel to your tag) is
   required, not optional.** Skip it and `tailscale funnel` just hangs.

---

## Before you start — checklist

- [ ] A **Linux host** with `systemd` and **Docker + Docker Compose v2**
      (`docker compose version` should print a version).
- [ ] A **free Tailscale account** — sign up at https://login.tailscale.com/start.
- [ ] Admin access to your Tailscale **admin console** (https://login.tailscale.com/admin).
- [ ] Phoenix cloned on the host:
      ```bash
      git clone https://github.com/ggichuru/phoenix.git ~/phoenix
      cd ~/phoenix
      ./setup.sh        # optional: brings up the local monitoring + landing stack
      ```

The steps below are **in order**. Do them once; after that, exposing a new service is a
single command (Step 6).

---

## Step 1 — Install Tailscale and join your tailnet

On the host:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

Open the printed login URL to authenticate the machine, then confirm it joined:

```bash
tailscale status
```

You should see this host in the list. In that output, note your **tailnet name** — it
looks like `tail1a2b3c.ts.net`. That's your `your-tailnet` in every URL below.

---

## Step 2 — Enable HTTPS for your tailnet (admin console)

Funnel is HTTPS-only, so your nodes need to be able to get certificates. In the admin
console (https://login.tailscale.com/admin):

1. Go to **DNS**.
2. Turn on **MagicDNS**.
3. Turn on **HTTPS Certificates**.

That's it for this step — two toggles.

---

## Step 3 — Grant Funnel to your tag (required)

Phoenix runs each exposed service as its own **tagged** Tailscale node (default tag:
`tag:phoenix`). Tailscale excludes tagged nodes from Funnel unless your **ACL policy**
says otherwise — so you grant it once here.

In the admin console go to **Access Controls** and edit the policy so it contains a
`tagOwners` entry for your tag and a `nodeAttrs` grant giving that tag the `funnel`
attribute. Add these (merge into whatever is already there):

```jsonc
{
  // ... your existing policy ...

  "tagOwners": {
    "tag:phoenix": ["autogroup:admin"]
  },

  "nodeAttrs": [
    // lets your tagged funnel nodes use Funnel
    { "target": ["tag:phoenix"], "attr": ["funnel"] }
  ]
}
```

Save. (If you'd rather not hand-edit the ACL, after Step 4 you can run
`./scripts/funnel-app.sh enable-acl`, which adds this grant for you via an OAuth client
and backs up your policy first — see Step 4's advanced note.)

> Using a different tag? Set `TS_TAG` in `.env` (Step 5) to match, and use that tag name
> everywhere in this step and Step 4.

---

## Step 4 — Get a Tailscale auth key

Each Phoenix service-node needs an **auth key** to join your tailnet.

**Easy path — a reusable key (recommended):**

1. Admin console → **Settings → Keys → Generate auth key**.
2. Turn on **Reusable** and **Ephemeral**.
3. Under **Tags**, select **`tag:phoenix`** (it exists now because you added it in Step 3).
4. Generate, copy the key (it starts `tskey-auth-…`), and save it on the host:
   ```bash
   printf '%s' 'tskey-auth-XXXXXXXX' > secrets/tailscale-authkey
   chmod 600 secrets/tailscale-authkey
   ```

Phoenix reads that file automatically. Done.

> **Advanced path — an OAuth client (keys auto-rotate).** Instead of a stored key, create
> an OAuth client (Settings → **OAuth clients**, scope **`devices:core`**, tag
> `tag:phoenix`) and save it as `secrets/tailscale-oauth.env`:
> ```
> TS_OAUTH_CLIENT_ID=...
> TS_OAUTH_CLIENT_SECRET=...
> ```
> Phoenix then mints a fresh ephemeral key on each deploy. With an OAuth client present you
> can also run `./scripts/funnel-app.sh enable-acl` to do Step 3 automatically. If both the
> key file and the OAuth file exist, the pasted key wins.

---

## Step 5 — Point Phoenix at your tailnet (optional)

`setup.sh` already copied `.env.example` to `.env`. You usually don't need to touch it —
Phoenix auto-detects your tailnet. Open `.env` only if you want to:

- `TS_TAG` — change the funnel tag (default `tag:phoenix`; must match Steps 3–4).
- `TS_TAILNET` — pin your `tailXXXX.ts.net` instead of auto-detecting.

---

## Step 6 — Expose your service (bring up a sidecar)

The command is always the same shape:

```bash
./scripts/funnel-sidecar.sh <name> <target> [--network <docker-net>]
```

- `<name>` — any label; it becomes the node `myapp-fe` and the URL
  `https://<name>-fe.your-tailnet.ts.net`.
- `<target>` — **where your app actually listens.** This is the one thing people get
  wrong, so pick the right case below.

The sidecar runs in **its own container**, so `127.0.0.1`/`localhost` in `<target>` would
mean *the sidecar itself*, not your machine. Use one of these two forms instead.

### Case A — your app runs on a host port (a "localhost app")

This covers anything reachable on the host as `localhost:PORT` — a plain process
(`node server.js`, `python -m http.server 8080`, a systemd service) **or** a container you
started with `-p 8080:80` (which publishes on `0.0.0.0:8080`).

```bash
# no app handy? start a throwaway one first:
docker run -d -p 8080:80 nginx

# expose it — use host.docker.internal, NOT 127.0.0.1:
./scripts/funnel-sidecar.sh myapp host.docker.internal:8080
```

Phoenix wires the host gateway into the sidecar for you, so `host.docker.internal:8080`
reaches your host's port 8080.

> One caveat: the app must listen on `0.0.0.0` (all interfaces), not only `127.0.0.1`.
> A `-p` published container already does. A bare process bound strictly to `127.0.0.1`
> won't be reachable — restart it on `0.0.0.0`, or use Case B.

### Case B — your app runs as a container on a docker network

Put the sidecar **on the same docker network** and target the app by its **container
name** and its **internal** port (the port inside the container, not a `-p` mapping):

```bash
# example: an app container named "myapp-web" listening on 3000, on network "my-net"
./scripts/funnel-sidecar.sh myapp myapp-web:3000 --network my-net
```

Find the network with `docker inspect -f '{{json .NetworkSettings.Networks}}' myapp-web`,
or `docker network ls`. This is the most robust option for Docker/Compose apps — no host
ports involved at all.

### It prints your public URL

```
[sidecar] URL: https://myapp-fe.your-tailnet.ts.net
[sidecar] recover anytime with:  docker restart myapp-tailscale-sidecar   (does NOT drop host SSH)
```

**Why this is the recommended path (SSH-safe):** the sidecar is a dedicated
`tailscale/tailscale` container that joins your tailnet as its own node and funnels on 443.
It **never touches your host's Tailscale daemon**, so a broken funnel can't knock you off
your own SSH session. Recovery is just `docker restart`.

### Manage your sidecars

```bash
./scripts/funnel-sidecar.sh list        # what's exposed right now
./scripts/funnel-sidecar.sh off myapp   # take one down
```

---

## Step 7 — Verify from the outside (the real proof)

Check it from a network that is **not** your host's — a host usually can't reach its own
funnel:

- On your **phone with Wi-Fi off** (so you're on cellular), open
  `https://myapp-fe.your-tailnet.ts.net`.
- Or from any other machine:
  ```bash
  curl -sSI https://myapp-fe.your-tailnet.ts.net | head -1
  ```
  Expect `HTTP/2 200` — or your app's normal status. A `401/403` is still success: it
  means the funnel reached your app and your app's own auth answered.

First request after setup may show a TLS error for up to a minute while the certificate
provisions — wait and retry (see Troubleshooting).

---

## Step 8 — Host many services on one funnel slot

You only get 3 public ports per node, so don't spend one per service. Funnel **one** port
at a reverse proxy that path-routes to everything. Phoenix ships a `Caddyfile.example` for
exactly this:

```bash
cp compose/caddy/Caddyfile.example compose/caddy/Caddyfile
# edit the routes, then run caddy listening on :8081 (host package or a container)
./scripts/funnel-app.sh 8081 --port 443
```

Now everything is public under one hostname:

```
https://<this-node>.<your-tailnet>.ts.net/kuma/
https://<this-node>.<your-tailnet>.ts.net/ntfy/
```

`funnel-app.sh` uses the **host** Tailscale daemon (not a sidecar) — the right tool for a
single front-door proxy. Manage it:

```bash
./scripts/funnel-app.sh list        # show the 3 slots and what's on them
./scripts/funnel-app.sh off 443     # tear the front door down
```

---

## Step 9 — Keep it alive across reboots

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

**`tailscale funnel` hangs, or "list of allowed nodes … does not include the one you are
using".** Your funnel node is tagged and the ACL hasn't granted it Funnel — you skipped or
mis-typed Step 3. Add your tag to the `funnel` `nodeAttrs` grant (or run
`./scripts/funnel-app.sh enable-acl`), and make sure the key's tag (Step 4) matches.

**TLS / "certificate" error for the first minute.** Tailscale provisions the HTTPS cert on
first request — wait 30–60s and retry. Confirm **HTTPS Certificates** is on (Step 2).

**"Funnel not available / not enabled."** Re-check the Step 2 toggles (MagicDNS + HTTPS
Certificates), and that your plan allows Funnel (the free plan does).

**Sidecar won't join the tailnet.** Almost always a bad/expired key or a tag mismatch: the
key's tag must equal your `TS_TAG`. Regenerate the key (Step 4) and re-run. Inspect it:
`docker logs myapp-tailscale-sidecar`.

**It works from the host but not from my phone.** A host usually can't reach its own funnel
(hairpin). Always test from a different network — that's the whole point of Step 7.

**Slow first byte over cellular.** Funnel relays through Tailscale's DERP servers; if the
nearest one is far from you, expect some added latency. Normal, not a fault.

**Tear everything down.** `./scripts/funnel-sidecar.sh off <name>` per service, and
`./scripts/funnel-app.sh off <port>` for the host-daemon front door.
