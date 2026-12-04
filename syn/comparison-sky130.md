# zuspec-synth vs hand-coded RTL vs XLS (DES, sky130hd)

The ECP5 comparison ([comparison.md](comparison.md)) restated on the sky130 open PDK, through
OpenROAD-flow-scripts (ORFS) driven by dv-flow-liborfs. Plan and status: [../sky130-plan.md](../sky130-plan.md) §0.

Two tiers:

- **Tier A (post-synthesis)**: every row, one 5 ns target, ORFS yosys synthesis + OpenSTA, unplaced.
  Achieved period = 5 ns − WNS, with 20% input/output delays.
- **Tier B (placed and routed)**: the headline pairs, full ORFS to Finish (place, CTS, route, fill),
  core utilization 30/40/50% (medians reported), STA on the routed design with SPEF and propagated
  clocks. Area = logic cells (+ memory macro), without fill/tap/decap. 0 DRC on every route.
- **Power**: OpenSTA on the routed design + SPEF, activity from a zero-delay gate-level simulation of
  each row's own routed netlist (all pins but 2 annotated). Workload: `tests/ref/des_rv_smoke_tb.sv`
  `+grouped +valid_pct=100 +ready_pct=100` (326 vectors each direction = 652 blocks, no gaps or
  backpressure), clock at the SDC period, averaged over the whole run (reset and drain included).

"um2·ns/block" = area x achieved period x cycles per block (lower is better; area-time).
"nJ/block" = power x run cycles x period / 652.

## 1. Iterative shape (1 block / 17 cycles) — vs hand-coded area_opt (ref-ao)

Routed at 6.5 ns, tt corner, medians over three utilizations:

| design | area um2 | FF | achieved ns | um2·ns/block | power mW | nJ/block |
|---|---|---|---|---|---|---|
| ref-ao (hand RTL + rv wrapper) | 19 614 | 255 | 5.39 | 1 800 610 | 5.34 | 0.590 |
| bare-ao (hand core, no wrapper, key on pins; 16 cyc) | 16 068 | 64 | 6.50 | 1 674 178 | — | — |
| **rpc1 (ours, default)** | **17 820** | **131** | **5.27** | **1 593 528** | **4.27** | **0.472** |

Ours vs ref-ao: area −9.2%, FF −49%, period −2.3% (within noise), area-time −11.5%, power −20%,
energy/block −20%. Post-synthesis (tier A, 5 ns) said period −25%; after placement ORFS timing repair
at 6.5 ns closes ref-ao's gap. bare-ao is smallest but slowest routed (I/O-bound: key on pins);
rpc1 beats it on area-time after routing. bare rows have no rv wrapper, so no power.

## 2. Pipelined shape (1 block / cycle) — vs hand-coded perf_opt (ref-po)

Routed at 5 ns, tt corner. ref-po's 32x64 FIFO measured four ways (u40 only for the memory rungs,
one fixed die each):

| design | area um2 | FF | achieved ns | um2·ns/block | power mW | nJ/block |
|---|---|---|---|---|---|---|
| ref-po, FIFO in flip-flops (median u30/40/50) | 217 620 | 4077 | 4.85 | 1 054 674 | 101.6 | 0.535 |
| ref-po, FIFO in generate_ram FF block | 200 574 | 2025 | 6.06 ! | 1 216 459 | 62.5 * | — |
| ref-po, FIFO in generate_ram latch block | 189 901 | 2025 | 5.98 ! | 1 135 171 | 62.4 * | — |
| ref-po, FIFO in OpenRAM SRAM 80x64 macro | 319 321 | 2090 | 5.77 ! | 1 841 494 | 77.3 ** | — |
| bare-po (hand core, no handshake/stall) | 129 238 | 1984 | 3.86 | 500 143 | — | — |
| **rpc0-pl9-skid (ours, 15 stages, skid in/out)** | **167 765** | **2206** | **4.13** | **693 086** | **67.9** | **0.349** |

Ours vs ref-po (FF FIFO): area −22.9%, FF −46%, period −14.8%, area-time −34%, power −33%,
energy/block −35%. Ours is also smaller than every memory rung (−12% vs the latch RAM, the smallest).

Caveats on the memory rungs (rows marked !, *, **):

- **! They miss 5 ns.** The failing path is ref-po's combinational FIFO read straight to the rsp
  output port (20% output delay): the generate_ram blocks read asynchronously (~3.5 ns), and the
  SRAM's dout comes from the falling edge in its .lib. Reg-to-reg they reach 4.28–4.33 ns
  (ref-po FF 4.13). Fixing it means registering rsp, which changes ref-po's wrapper (latency and
  handshake); we did not, so these rows are ref-po as written, not a re-designed perf_opt.
- **\* generate_ram power excludes the RAM array**: its .lib has no power tables. The array's own
  switching is missing, so 62 mW is a lower bound and not comparable to our 67.9 mW.
- **\*\* SRAM .lib is uncalibrated** (OpenRAM generator output): its timing and its 13.7 mW macro
  power are not silicon numbers. Logic alone is 63.6 mW.
- **The SRAM is oversized**: the nearest pre-built sky130 OpenRAM macro is 80x64 (2.5x the words,
  plus 16 bits), 182k um2 of the 319k. At 32x64 an SRAM never wins on sky130 (crossover study:
  fw-hdl-sync `docs/design/memory-crossover-sky130.md`; SRAM wins only from about 256x64).
- The memory rungs use larger fixed dies (578k–810k um2 vs 505k) because the RAM blocks are wide.

So on sky130 there is no ASIC equivalent of ref-po's ECP5 LUT-RAM that both fits and meets 5 ns:
the FF FIFO (the ASIC default) is the fair reference, and ours wins against it on every axis.

## 3. All rows post-synthesis (tier A, 5 ns target), incl. XLS

| design | area um2 | FF | achieved ns | cyc/blk | um2·ns/block |
|---|---|---|---|---|---|
| ref-ao | 18 212 | 255 | 6.53 | 17 | 2 021 002 |
| bare-ao | 13 180 | 64 | 5.65 | 16 | 1 191 894 |
| rpc1 (ours) | 16 900 | 131 | 4.87 | 17 | 1 399 524 |
| rpc2 (ours) | 24 507 | 129 | 6.79 | 9 | 1 497 027 |
| rpc4 (ours) | 39 239 | 127 | 10.84 | 5 | 2 126 440 |
| rpc8 (ours) | 63 478 | 125 | 16.96 | 3 | 3 229 056 |
| rpc0-opt (ours, 16 rounds unrolled) | 105 450 | 66 | 32.78 | 2 | 6 913 091 |
| rpc1-xls (16 rounds, XLS) | 98 220 | 0 | 32.75 | 1 | 3 217 167 |
| q1-round (ours) | 12 117 | 125 | 4.58 | 17 | 943 656 |
| q1-round-xls | 12 184 | 125 | 4.56 | 17 | 945 001 |
| ref-po (FIFO in FFs) | 201 047 | 4077 | 4.57 | 1 | 918 765 |
| bare-po | 120 969 | 1984 | 4.18 | 1 | 505 929 |
| rpc0-pl9-skid (ours) | 160 295 | 2206 | 3.20 | 1 | 512 367 |

vs XLS: one round per cycle, ours and XLS are the same (area ±0.5%, period ±0.4%; on ECP5 ours was
−24% LUT4 and XLS +10% MHz). Fully unrolled, XLS is 7% smaller at the same period (ECP5: 2%).
XLS was not run pipelined, so there is still no XLS row at our best point.

## 4. ECP5 vs sky130 rankings

| comparison | ECP5 | sky130 | same? |
|---|---|---|---|
| rpc1 vs ref-ao | −30% LUT4, −49% FF, +4% MHz | routed −9% area, −49% FF, period tie, −20% power | yes (smaller margin) |
| rpc0-pl9-skid vs ref-po (FF FIFO) | better on every axis | −23% area, −15% period, −33% power | yes |
| rpc0-pl9-skid vs ref-po (RAM FIFO) | −2% LUT4, +12% MHz | smaller and faster than every memory rung | yes |
| pipeline dominates rpc2/4/8 | yes | yes (147/92/59 MHz) | yes |
| q1-round ours vs XLS | ours −24% LUT4, XLS +10% MHz | tie | narrower |
| rpc1 vs bare-ao on area-time | rpc1 wins | synth: bare-ao wins; routed: rpc1 wins (−5%) | yes after routing |
| bare-po vs rpc0-pl9-skid | bare-po −22% area-time | synth: tie; routed: bare-po −28% | yes after routing |

The two tier-A disagreements disappear after place and route: post-synthesis STA without placement
favours the bare cores (no I/O wrapper, no wire load). No ranking contradicts ECP5. The margins shrink
on the iterative shape, probably (not isolated) because ECP5's LUT4 count rewards our logic restructuring more than sky130's
richer cell library (complex gates absorb part of what we save), and ref-ao's period gap is closed
by ORFS's timing repair, which nextpnr does not do.

## 5. Shape choices made with ECP5 delay models

zuspec-synth picks shapes with delay models characterised on ECP5 (`zuspec.synth.proc.charact`,
`synth_lattice` + nextpnr-ecp5). Nothing is characterised for sky130, so every sky130 row uses
ECP5-chosen shapes:

- **rpc0-pl9-skid** is the pipeline cut for a 9 ns ECP5 period (15 stage registers). On sky130 it
  reaches 3.20 ns post-synthesis and 4.13 ns routed, well under the 5 ns target: for a 5 ns sky130
  goal it is over-pipelined. A sky130 model would cut fewer stages and save stage flip-flops
  (how many fewer is untried: the routed slack, 0.87 ns of 5, suggests a few stages, not half).
  It would not change the ranking against ref-po, which already loses at 15 stages.
- **Goal-derived shapes (Q6)** — "pick the shape that meets period P / rate R" — are not usable on
  sky130 as they stand: the period estimates are ECP5 nanoseconds, roughly 1.6–2x sky130's
  (ECP5 ~6.9 ns routed vs sky130 4.13 ns for the same pl9 netlist).
- **rpc1** carries hand-written point-fix 3c, chosen for ECP5's critical path. On sky130 rpc1's
  period edge over ref-ao is within noise after routing; whether 3c helps or hurts here is untested.

## Verdict by axis (sky130)

- **Area**: we win at both endpoints routed (−9% iterative, −23% pipelined vs the FF-FIFO ref-po,
  −12% vs its smallest RAM variant). XLS ties us on the round and is 7% smaller fully unrolled.
- **Flip-flops**: −49% iterative, −46% pipelined (ref-po's FIFO is 2048 FFs on an ASIC).
- **Period**: tie iterative (routed), −15% pipelined; the RAM variants of ref-po miss 5 ns.
- **Power / energy**: −20% iterative, −33% pipelined at the same workload; the pipeline is the most
  energy-efficient DES we measured (0.35 nJ/block vs 0.47 for rpc1).
- **Throughput / area-time**: best of the like-for-like rows at both endpoints (−11.5%, −34%).
- **Shape range and verification**: as on ECP5 (one source, every shape lockstep-checked); the
  sky130 rows are the same RTL as the ECP5 rows.

## Where we lose

- The bare hand cores without handshake: bare-po is 23% smaller and 7% faster than our pipeline
  routed (area-time −28%); not a like-for-like target, but it is headroom.
- Middle unroll shapes (rpc2..rpc8) remain poor; the pipeline dominates them.
- Fully unrolled single-cycle: XLS 7% smaller.
- Shape choice uses ECP5 delay models (§5): the pipeline is over-cut for sky130 and goal-driven shapes
  are not calibrated.
- Run time: the pipelined pair takes ~16 min of P&R for 9 runs; the full grid ~2.5 min post-synthesis.
- Limits of the evidence: one design, tt corner only, open tools only, one workload (full rate,
  no gaps), generate_ram and SRAM power not fully characterised.

## Versions and settings

- PDK: sky130hd (`sky130_fd_sc_hd`), tt corner 25 C 1.8 V; platform built by dv-flow-liborfs
  `dv-flow-liborfs-sky130hd` from ORFS 195e64c (2026-02-19) scripts.
- Tools: Yosys 0.71 (b4c586fd3), OpenROAD 26Q4-2219-g51fef07fed, Verilator 5.055 devel
  (v5.054-182-g4ab62c3ab) for gate-level VCDs; SV converted with sv2v (`syn/sky130/sv2v.py`).
- Gate-level simulation models: SkyWater `sky130_fd_sc_hd.v -DFUNCTIONAL` + `syn/sky130/udp_models.v`;
  generate_ram `_beh.v` models; `syn/sky130/sram_80x64_sim.v` (OpenRAM model, zero delay).
- Clocks: 6.5 ns (ao pair), 5 ns (po pair and tier A); I/O delays 20% of the period; utilizations
  30/40/50% (memory rungs 40% on fixed dies 760–900 um square).
- liborfs: local, uncommitted changes (SynthReport reads the routed design after Finish; critical
  path in the report log).

## Regenerate (fw-des root)

```
# tier A, all 13 rows -> rundir/org.fwip.des.syn-sky130/compare.md
XLS_BIN=$PWD/packages/xlsynth/bin direnv exec . dfm run -j 8 syn-sky130
# tier B rows (writes syn/sky130/pnr.yaml from PAIRS), then the gate-level VCDs and both pairs
direnv exec . python syn/sky130/gen_pnr.py
direnv exec . dfm run -j 5 pnr-sky130-ao
direnv exec . dfm run -j 6 pnr-sky130-po          # ~16 min; dfm resumes if interrupted
direnv exec . sh syn/sky130/make_vcd.sh           # then delete rundir/*sky130-*-power and rerun the pairs
```

Tables: `rundir/org.fwip.des.pnr-sky130-{ao,po}/compare.md`.
