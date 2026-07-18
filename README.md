# 🔥 Phoenix

**Monitor any Linux host, and put your own services on the public internet — with a real
HTTPS URL, in about 15 minutes.** Powered by [Tailscale
Funnel](https://tailscale.com/kb/1223/funnel): no port-forwarding, no static IP, and it
works even behind CGNAT (the shared-IP setup most home and mobile ISPs use).

**No cloud sign-up. No phone-home. Nothing you configure or generate is ever committed.**

---

## What you get

Run one command per service and it becomes reachable from anywhere:

```bash
./scripts/funnel-sidecar.sh myapp host.docker.internal:8080
# → https://myapp-fe.your-tailnet.ts.net   (public HTTPS, SSH-safe)
```

Plus a small local dashboard (uptime monitoring + notifications + a landing page).

---

## How it works (in one paragraph)

[Tailscale](https://tailscale.com) is a private network for your machines. **Funnel** is
its feature that publishes one service to the public internet over HTTPS — Tailscale
handles the certificate and relays traffic inward, so you never open a port or expose your
IP. Phoenix wraps Funnel in a few small scripts and gives you a copy-paste tutorial, so a
first-timer can go from nothing to a live public URL without becoming a networking expert.

---

## Get started

You'll need a **Linux host** with **Docker + Docker Compose v2**, and a **free
[Tailscale](https://login.tailscale.com/start) account**.

```bash
git clone https://github.com/ggichuru/phoenix.git ~/phoenix
cd ~/phoenix
./setup.sh          # brings up the local monitoring + landing stack
```

Then follow **[docs/FUNNEL-TUTORIAL.md](docs/FUNNEL-TUTORIAL.md)** — it walks you through,
in order:

1. Install Tailscale and join your tailnet.
2. Enable HTTPS for your tailnet (two admin-console toggles).
3. Grant Funnel to your tag (one ACL edit — **required**, and the tutorial gives the exact
   snippet).
4. Create an auth key.
5. Expose a service and get your public URL.
6. Verify it from your phone.

Everything after the one-time setup is a single command per service.

---

## Connecting Phoenix to your app

Phoenix exposes your service by running a small dedicated Tailscale container (a
"sidecar") next to it. You point it at wherever your app already listens — two cases:

| Your app runs as… | Command |
|---|---|
| **A process / host port** (e.g. `localhost:8080`, or a container started with `-p 8080:80`) | `./scripts/funnel-sidecar.sh myapp host.docker.internal:8080` |
| **A container on a docker network** (Compose, etc.) | `./scripts/funnel-sidecar.sh myapp myapp-web:3000 --network my-net` |

> Use `host.docker.internal`, **not** `127.0.0.1` — the sidecar has its own network, so
> `127.0.0.1` would point at the sidecar itself. The tutorial explains both cases in
> detail. Both are tested end-to-end (see [docs/PROOF.md](docs/PROOF.md)).

Manage what's exposed:

```bash
./scripts/funnel-sidecar.sh list        # what's public right now
./scripts/funnel-sidecar.sh off myapp   # take one down
```

---

## Why the "sidecar" is the default

Each exposed service gets its **own** Tailscale node in its own container. That means a
broken funnel can **never** knock you off your host's SSH — recovery is just
`docker restart`. (There's also `funnel-app.sh`, which uses the host daemon and is the
right tool for putting *many* services behind one URL — see tutorial Step 8.)

---

## What's in the box

| File | What it does |
|---|---|
| `scripts/funnel-sidecar.sh` | Expose a service publicly via a dedicated sidecar. **SSH-safe** — the default. |
| `scripts/funnel-app.sh` | Expose via the host daemon; the tool for one front-door proxy across many apps. |
| `scripts/sidecar-watchdog.sh` | Restart a dead funnel sidecar automatically. |
| `compose/docker-compose.yml` | Slim local stack: Uptime Kuma + ntfy + a landing page. |
| `setup.sh` | One-command bring-up of the local stack. |
| `docs/FUNNEL-TUTORIAL.md` | The step-by-step walkthrough. |

---

## Scope — what this is (and isn't)

> **Core (any Linux host):** monitoring + Tailscale funnel. That's the whole product, and
> it's host-agnostic — a VPS, a Raspberry Pi, a mini-PC, a workstation.
>
> **Extras (NVIDIA DGX Spark only):** power recovery, out-of-band KVM, GPU compute tiering
> — a *separate* concern for that one machine, documented in
> [docs/EXTRAS-DGX-SPARK.md](docs/EXTRAS-DGX-SPARK.md). **Not** part of, or required by,
> the core.

---

## Status

> **Monitoring stack:** ✅ proven on **aarch64** from a clean checkout (Kuma, ntfy, and the
> landing page all serve; `setup.sh` fails closed without Docker).
>
> **Funnel:** ✅ proven end-to-end on a real tailnet — the SSH-safe sidecar produced a live
> `https://…ts.net` URL that served an app **verified from outside the host's network**,
> for **both** a host-port app and a container-on-a-network app.
> See [docs/PROOF.md](docs/PROOF.md).
>
> **Still unverified (honest):** **x86_64** and a **physically separate host / VPS** —
> runs were on the author's aarch64 box. We don't claim a blanket "runs anywhere" until
> those are recorded too.

---

## Privacy

`secrets/`, `.env`, `sidecar-configs/`, and any state are git-ignored. Auth keys live only
in `secrets/` on your host. Nothing you configure or generate is committed or sent anywhere
but your own tailnet.

## License

[Apache-2.0](LICENSE).
