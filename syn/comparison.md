# zuspec-synth vs hand-coded RTL vs XLS (DES, ECP5)

All numbers: yosys + nextpnr-ecp5, LFE5U-85F, speed 6 (s8 where noted), median of 3 seeds.
Sources: [results-q0.md](results-q0.md), [results-q5.md](results-q5.md), [results-q6.md](results-q6.md), [results-algo.md](results-algo.md) (X1.3e.4, C3),
`python syn/qor_table.py` (fw-des root). "ns·LUT4/block" = LUT4 x clock period x cycles per block
(lower is better; area-time).

## 1. Iterative shape (1 block / 17 cycles) — vs hand-coded area_opt (ref-ao)

| design | LUT4 | FF | MHz s6 / s8 | ns·LUT4/block |
|---|---|---|---|---|
| ref-ao (hand RTL + rv wrapper) | 1033 | 255 | 115.1 / 149.1 | 152 517 |
| bare-ao (hand core, no wrapper, key on pins) | 1038 | 64 | 144.8 / 188.1 | 114 711 |
| **rpc1 (ours, default)** | **722** | **131** | **119.5 / 147.6** | **~102 700** |
| rpc1 without kept point-fix 3c | 811 | 131 | 106.6 | ~129 300 |

Ours: -30% LUT4, -49% FF, +4% MHz at s6 (-1% at s8). Beats even the bare core on area-time.
Caveat: the Fmax win depends on hand-written fix 3c (kept on); the general passes alone miss
ref-ao's period by ~7%.

## 2. Pipelined shape (1 block / cycle) — vs hand-coded perf_opt (ref-po)

| design | LUT4 | FF | MHz s6 / s8 | ns·LUT4/block |
|---|---|---|---|---|
| ref-po (hand RTL, FIFO in 32 LUT-RAMs; 3918 LUT4 incl. RAM) | 3702 | 2029 | 128.6 / 175.2 | 28 790 |
| ref-po-ff (FIFO in FFs) | 5366 | 4077 | 143.1 / 187.3 | 37 503 |
| bare-po (hand core, no handshake/stall) | 3519 | 1984 | 168.7 / 217.7 | 20 854 |
| **rpc0-pl9-skid (ours, 15 stages, skid in/out, global stall)** | **3848** | **2206** | **144.7 / 200.3** | **~26 600** |

Ours: vs ref-po -2% LUT4 (counting its RAM), +9% FF, +12% MHz s6 (+14% s8), ~8% better area-time.
vs ref-po-ff: better on every axis. Still behind the bare perf_opt core (no handshake), which is
not a like-for-like target but shows ~15% Fmax headroom.

## 3. vs XLS (same fe-sv source through zuspec-be-xls)

| design | LUT4 | FF | MHz s6 / s8 | note |
|---|---|---|---|---|
| q1-round, ours | 554 | 125 | 118.7 / 152.2 | one round/cycle |
| q1-round, XLS | 731 | 125 | 130.5 / 165.5 | ours -24% LUT4, XLS +10% MHz |
| rpc0-opt (16 rounds unrolled), ours | 9542 | 66 | ~13 registered | 1 block / 2 cycles |
| rpc1-xls (16 rounds, 1 stage) | 9340 | 0 | ~13.6 (flopped) | 1 block / cycle; XLS -2% LUT4 |

XLS was never run with `pipeline_stages` on DES, so there is no XLS row at the pipelined point
(where our best result is). That is the main missing comparison.

## Verdict by axis

- **Area (LUT4)**: we win at the iterative point (-30% vs hand, -24% vs XLS on the round) and
  tie hand RTL at the pipelined point. Fully unrolled, XLS is ~2% smaller.
- **Flip-flops**: big win iterative (-49%); +9% pipelined (more stage registers than perf_opt).
- **Fmax**: win pipelined (+12% vs ref-po); small win iterative (s6 only, and only with fix 3c);
  XLS maps a single round ~10% faster.
- **Throughput / area-time**: best of the three at both endpoints we measured.
- **Shape range**: one source gives the whole curve (rpc1..rpc8, rpc0, pipelines) and the shape
  can be picked from a period/rate goal; met both hand-RTL goals (Q6). Hand RTL is two separate
  designs; XLS needs per-shape settings.
- **Verification**: every shape lockstep-checked, optimizer passes checked as they run,
  unbounded equivalence proved on rpc1/rpc4 (not rpc0).
- **Where we lose**: middle unroll shapes (rpc2..rpc8) are poor (24-76 MHz, 8-9 Mblk/s; the
  pipeline dominates them); compile time (rpc0 lowering ~1 min, yosys up to 1 h on unrolled
  shapes; pipeline ~18 s + ~35 s pnr); the area estimate used to pick shapes is off by up to 1.5x
  across families; one design (DES), one FPGA family, open tools only.
