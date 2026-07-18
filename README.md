# 🔥 Phoenix

**Monitor any Linux host and put your services on the public internet — in about 15
minutes, from one copy-paste tutorial.** Powered by [Tailscale
Funnel](https://tailscale.com/kb/1223/funnel): public HTTPS with no port-forwarding, no
static IP, and it works behind CGNAT.

**No cloud sign-up. No phone-home. Nothing you generate is committed.**

---

## Quick start

```bash
git clone https://github.com/ggichuru/phoenix.git ~/phoenix
cd ~/phoenix
./setup.sh
```

That brings up a small local stack (Uptime Kuma + ntfy + a landing page). Then follow
**[docs/FUNNEL-TUTORIAL.md](docs/FUNNEL-TUTORIAL.md)** to give one of your services a
public URL like `https://myapp-fe.your-tailnet.ts.net`.

The one command you'll remember:

```bash
./scripts/funnel-sidecar.sh myapp host.docker.internal:8080
# -> https://myapp-fe.your-tailnet.ts.net   (SSH-safe: never drops your own session)
```

---

## What's in the box

| Piece | What it does |
|---|---|
| `scripts/funnel-sidecar.sh` | Expose a service publicly via a dedicated Tailscale sidecar container. **SSH-safe** (recommended default). |
| `scripts/funnel-app.sh` | Expose via the host Tailscale daemon; the tool for a single front-door reverse proxy across the 3 funnel slots. |
| `scripts/sidecar-watchdog.sh` | Restart a dead funnel sidecar automatically (SSH-safe). |
| `compose/docker-compose.yml` | Slim monitoring + landing stack (Kuma, ntfy, homepage). |
| `docs/FUNNEL-TUTORIAL.md` | The zero-to-public-URL walkthrough. |

---

## Scope — what this is (and isn't)

> **Core (any Linux host):** monitoring + Tailscale funnel. This is the whole product,
> and it's host-agnostic — a VPS, a Raspberry Pi, a mini-PC, a workstation.
>
> **Extras (NVIDIA DGX Spark only):** power recovery, out-of-band KVM, and GPU compute
> tiering are a *separate* concern for that specific box — see
> [docs/EXTRAS-DGX-SPARK.md](docs/EXTRAS-DGX-SPARK.md). They are **not** part of, or
> required by, the core product.

---

## Status

> **Monitoring stack:** ✅ proven on **aarch64** from a clean checkout (Kuma, ntfy, and
> the landing page all serve; `setup.sh` fails closed without Docker).
>
> **Funnel public-URL path:** ✅ proven end-to-end on a real tailnet — the SSH-safe
> sidecar produced a live `https://…ts.net` URL that served an origin **verified from
> outside the host's network**. See [docs/PROOF.md](docs/PROOF.md).
>
> **Still unverified (honest):** **x86_64** and a **physically separate host/VPS** (runs
> were on the author's aarch64 box). We don't claim a blanket "runs anywhere" until those
> are recorded too.

---

## Requirements

- A Linux host with `systemd` and **Docker + Docker Compose v2**.
- A free [Tailscale](https://login.tailscale.com/start) account.

## Privacy

`secrets/`, `.env`, `sidecar-configs/`, and any state are git-ignored. Auth keys live
only in `secrets/` on your host. Nothing you configure or generate is committed or sent
anywhere but your own tailnet.

## License

[Apache-2.0](LICENSE).
