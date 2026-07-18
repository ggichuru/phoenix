# Extras: NVIDIA DGX Spark

Phoenix's **core** (monitoring + funnel) is host-agnostic and needs nothing on this
page. This page exists only to be honest about a set of concerns that apply to **one
specific machine** — the NVIDIA DGX Spark (GB10, ARM aarch64) — and are deliberately
**not** part of the core product.

## Why they're separate

The DGX Spark Founders Edition has **no BMC and no out-of-band management**. That makes
remote power, KVM, and recovery into external bolt-ons that only make sense on that box.
Bundling them into a "run anywhere" product would be dishonest — a VPS or a Pi neither
has nor needs them.

## What the DGX Spark extras cover

- **Power recovery** — BIOS AC-recovery, smart-plug power cycling, UPS/NUT shutdown.
- **Out-of-band KVM** — JetKVM / PiKVM style access when the OS is unreachable.
- **Compute tiering** — GB10 unified-memory budgeting and core fencing.
- **Liveness** — `systemd Restart=always` patterns for GPU services.
- **Site realities** — CGNAT, grid instability, ISP DNS-blackhole resilience.

## Where they live

These are **not** shipped in Phoenix. They are maintained separately as operator
doctrine for that hardware. If you own a DGX Spark and want that layer, that material is
kept in the author's private ops repo and the `dgx-spark-remote-ops` operator guide —
ask the maintainer.

The line is simple: **if it only matters because the machine is a DGX Spark, it's an
extra, not the product.**
