# fw-des on sky130: the ORFS measurement and QoR flow

Plan, 2026-12-04. fw-des already beats both freecores references on ECP5
([syn/comparison.md](syn/comparison.md)). This plan moves that comparison to
the sky130 open PDK. It builds the measurement flow that every fw-hdl proof
point will use, with fw-des as the first design because its rows, benches and
expected rankings are already known. If sky130 tells a different story from
ECP5, the cause is the flow or the technology, not the design.

Background and decisions: fw-hdl
`docs/design/research/proof-point-designs.md` §2 (flow, fairness rules,
layering) in `/packets/featherweight-hdl/fw-hdl-sync`.

## User benefit

A designer gets fw-des's "one source, both hand-written shapes beaten" result
on a real, manufacturable ASIC node: area in µm², achieved clock period,
cycles per block and relative power, next to freecores area_opt and
perf_opt under identical conditions. Any other fw-hdl design gets the same
table by declaring its rows in a `flow.yaml`, with no hand measurement.

## §0 Status

| Step | What | State |
|---|---|---|
| S0 | liborfs in the packet; gcd on nangate45 runs | done |
| L1 | `dv-flow-liborfs-sky130hd` platform package; gcd on sky130hd | done |
| L2 | Tier A: post-synthesis timing and area task | done |
| L3 | Power task (VCD-driven) | done |
| L4 | Compare (QoR) task: per-row JSON → table and curve | done |
| M1 | `orfs.GenerateRam`: standard-cell RAM from OpenROAD `generate_ram` | done |
| M2 | OpenRAM sky130 macros through Synth/Floorplan/STA/power | done |
| M3 | Memory crossover study (FF / generate_ram FF / latch / OpenRAM) | **Done.** Crossover doc: fw-hdl-sync docs/design/memory-crossover-sky130.md (linked from memory-implementations.md §0, §4); table: liborfs examples/memory_crossover_sky130hd/memx.md. Latch gen-ram smallest from 16x32 up (29-35 um2/bit vs FF 42-46); gen-ram FF beats FF from 16x32, not at 8 bits; SRAM wins only at 256x64 (25.9 vs latch 28.75 um2/bit); SRAM timing/power uncalibrated generator .lib. Open: 1024-word gen-rams fail Place (RSZ-0090); FF 256x32/256x64/1024x* post-synthesis only; gen-ram power excludes the array (default-activity figure added). Detail: M3a-M3c2 in the runner's notes. |
| D1 | fw-des rows through tier A (one 5 ns target; grid moved to D2) | **Done.** `dfm run -j 8 syn-sky130` (~2.5 min clean; XLS rows need `XLS_BIN=<fw-des>/packages/xlsynth/bin`) -> rundir/org.fwip.des.syn-sky130/compare.md; 13 rows, none dropped (slowest rpc1-xls synth 74 s). Achieved = 5 ns - WNS incl. 20% I/O delays, unplaced. ref-po = ref-po-ff here (FIFO in FFs). **Agrees with ECP5:** rpc1 beats ref-ao (area -7%, FF -49%, period -25%, area-time -31%; ECP5 -30% LUT4, +4% MHz); rpc0-pl9-skid beats ref-po (area -20%, FF -46%, period -30%, area-time -44%); pipeline dominates rpc2/4/8 (147/92/59 MHz); q1-round ours = XLS (area +-0.5%, period +-0.4%; ECP5 ours -24% LUT4, XLS +10% MHz); rpc1-xls 7% smaller than rpc0-opt, same period. **Disagrees:** bare-ao beats rpc1 on area-time (1.19 vs 1.40 Mum2*ns/blk; ECP5 rpc1 won) - area 13180 vs 16900 um2; bare-po vs pl9-skid near tie (0.506 vs 0.512; ECP5 bare-po 22% better): pl9-skid has the shortest period of all rows (3.20 ns vs 4.18). Fix on the way: shared SDC takes `clock` or `clk` (bare cores). Not wired: per-row eq dependency (rtl-eq passed by hand this step). |
| D2 | Tier B and power at the reference points | **Done.** `python syn/sky130/gen_pnr.py` writes fragment syn/sky130/pnr.yaml; `dfm run -j 5 pnr-sky130-ao` (~6 min), `dfm run -j 6 pnr-sky130-po` (~16 min) -> rundir/org.fwip.des.pnr-sky130-<pair>/compare.md. Full ORFS to Finish, tt, utilization 30/40/50 (medians below), 0 DRC on all 18 routes. liborfs SynthReport now reports the routed design after Finish (SPEF, propagated clocks, logic-cell area without fill/tap). **ao @ 6.5 ns:** rpc1 vs ref-ao area -9.2% (17820 vs 19614 um2), FF -49%, period -2.3% (noise; 5.27 vs 5.39 ns), area-time -11.5%; synth-only period gap (-25%) closes after timing repair. bare-ao smallest (16068) but slowest (6.50 ns, key on pins), area-time -7% vs ref-ao: rpc1 beats it again post-route. **po @ 5 ns:** rpc0-pl9-skid vs ref-po (FIFO in FFs) area -22.9% (167765 vs 217620), FF -46%, period -14.8% (4.13 vs 4.85 ns), area-time -34%; bare-po floor 129238 um2 / 3.86 ns (area-time -27% vs ours). **Power** (orfs.Power on the routed design + SPEF; VCD from a zero-delay gate-level run of each row's own 6_final.v, `sh syn/sky130/make_vcd.sh` (verilator, sky130_fd_sc_hd.v -DFUNCTIONAL + syn/sky130/udp_models.v), same 652-block no-gap workload at the SDC period, all pins annotated; medians): rpc1 4.27 vs ref-ao 5.34 mW (-20%; 0.47 vs 0.59 nJ/block), rpc0-pl9-skid 67.9 vs ref-po 101.6 mW (-33%; 0.35 vs 0.54 nJ/block). bare-* have no rv wrapper: no power. An RTL-level VCD annotated only ~4% of pins and gave a bogus -58%: don't use it. |
| D2b | ref-po's 32x64 FIFO three ways (FF, generate_ram, OpenRAM macro) | **Done.** syn/sky130/des_po_rv_mem.sv: ref-po's control with the FIFO as a memory port; tops des_po_rv_gff / _glatch (generate_ram 32x64, async read, drop-in) / _sram (sky130_sram_1rw1r_80x64_8, oversized 2x words + 16 bits; read address = next rd_ptr, same-edge write bypass). All pass the smoke bench at RTL (full rate and backpressure; SRAM sim needs syn/sky130/sram_80x64_sim.v: no X at the edge, DELAY 0). Rows in gen_pnr.py PAIRS['po'] + MEM (fixed die, one floorplan, named -u40). Routed @5 ns, logic+macro area / die / achieved: FF (ref-po u40) 218643 / 505k / 4.88 ns; gen-ram FF 200574 / 810k / 6.06; gen-ram latch 189901 (-13%) / 578k / 5.98; SRAM 319321 (+46%; macro 182k) / 810k / 5.77. rpc0-pl9-skid 167765 / 4.13 ns is still smallest. All three memory rungs miss 5 ns on the FIFO read -> rsp output (20% output delay): gen-ram async read ~3.5 ns; SRAM dout from the falling edge. Reg-to-reg min period 4.28-4.33 ns (ref-po 4.13). Power (gate-level VCD, 652 blocks, `make_vcd.sh` with the RAM models): FF 102.8 mW; gen-ram FF 62.5 / latch 62.4 mW *without the array* (generate_ram .lib has no power tables); SRAM 77.3 mW incl. macro 13.7 mW (uncalibrated .lib), logic 63.6; rpc0-pl9-skid 68.0. pins_unannotated 2 on all. |
| D3 | Write-up: `syn/comparison-sky130.md`; ECP5 vs sky130 rankings | **Done.** [syn/comparison-sky130.md](syn/comparison-sky130.md), linked from README. No ranking contradicts ECP5 after routing (tier-A bare-core disagreements vanish). Shape mismatch: rpc0-pl9-skid is cut for a 9 ns ECP5 period and routes at 4.13 ns on sky130 (over-pipelined for 5 ns); goal-derived shapes (Q6) use ECP5 ns (~1.7x sky130). D4 waits on the owner. |
| D4 | (stretch; ask first) sky130 delay models for zuspec-synth shape choice | **Scoped, not implemented** (owner: scope). Extend zuspec-synth `proc/charact` with a `sky130hd` target: same OPS/design()/fit(), per-op liborfs Synth + global Place + OpenSTA with placement parasitics, area in um2, lut_k 0; writes `models/sky130hd-tt.json`, selected by one new `target` option (today `ecp5-s6` is the default in run_lower/shape/shape_search). Check: Q6 shape at 5 ns has fewer stages than pl9 and routes at 5 ns with less area. Detail: packet notes D4.md. See §5 TODO. |

Status notes (newest last):

- 2026-12-04: plan written.
- 2026-12-04 S0: liborfs is a git checkout in `packages/dv-flow-liborfs` (fw-des
  `ivpm.yaml` dev set). ivpm doesn't pip-install the mono-repo's sub-packages:
  `uv pip install --python packages/python/bin/python --no-deps -e
  packages/dv-flow-liborfs/packages/<pkg>` for dv-flow-liborfs, -nangate45, -sky130hd.
  openroad-bin 26Q4-2219 works on this host (no conda/Docker needed). The
  nangate45 package's `share/nangate45/lib/` is not in git (the repo
  `.gitignore` has `lib/`), so a fresh clone fails Synth;
  `python src/build_platform.py` (now runnable, finds ORFS via `$ORFS_ROOT` or
  an `OpenROAD-flow-scripts` next to the repo) fills it. gcd nangate45 reaches
  Finish in 19 s.
- 2026-12-04 L1: `packages/dv-flow-liborfs-sky130hd` (platform copied at build
  time; `share/` gitignored), `examples/gcd_sky130hd`,
  `tests/system/test_gcd_sky130hd.py`. **ORFS version:** liborfs bundles ORFS
  scripts from about ORFS 195e64c (2026-02-19). ivpm's unpinned ORFS clone
  (0a50d3f) has newer platforms and scripts that liborfs can't drive
  (`global_connect.tcl`, `UNSET_ABC9_BOX_CELLS`...), so the sky130hd platform
  is built from 195e64c (`ORFS_ROOT=~/.ivpm/cache/OpenROAD-flow-scripts/195e64c...`).
  This is the fixed ORFS version for §2. Fixed the liborfs config.mk parser for `+=`
  (sky130hd's DONT_USE_CELLS). gcd sky130hd @1.1 ns: 485 cells, 4292 µm²,
  WNS −2.45 ns (ORFS rules: ≤5056 µm², WNS ≥ −2.29 without our 0.29 ns latency). 25 s.
- 2026-12-04 PDK source (owner session): the platform data now comes from the
  edapack openroad-bin release instead of an ORFS checkout. Each release
  ships `openroad-pdk-<pdk>.tar.gz` beside the binary (26Q4-2219's are from
  ORFS 528ad3d); fw-des `ivpm.yaml` adds `openroad-pdk-sky130` (gh-rls,
  `file:` asset, `dep-set: default-dev`) and `orfs.sky130hd.Platform` /
  `SramMacro` default to `${{ env.IVPM_PACKAGES }}/openroad-pdk-sky130`
  (`pdk_dir` param). liborfs no longer clones OpenROAD-flow-scripts, the
  `build_platform.py` copies and the 220 MB `share/` trees are gone, and the
  bundled ORFS scripts are refreshed by hand with
  `tools/refresh_orfs_scripts.py --orfs <checkout>`. The sky130ram LEF
  cleanup moves into the openroad-bin release build
  (`scripts/clean_sky130ram_lef.py`); until a release carries it, SramMacro
  cleans the LEF into its rundir and says so. ivpm fix (checkout
  `~/projects/edapack/ivpm`, main): an explicit `file:` naming one
  platform-neutral asset now selects it instead of the source archive.
  Checked: ref-ao synth report unchanged (18212 µm², WNS −1528) and the
  ref-po-sram u40 floorplan passes with the release LEF. Not committed.

- 2026-12-04 L2: `orfs.SynthReport` (liborfs `orfs_synth_report.py`, flow.dv):
  loads 1_synth.odb + 1_synth.sdc via ORFS `load.tcl` (ideal clocks, no
  parasitics), writes `qor.json` (cell area, cells, FFs, WNS/TNS, achieved
  period = target − WNS, `min_period_ps` from report_clock_min_period, liberty,
  tool versions). Unit tests `tests/unit/test_synth_report.py`; gcd example has
  `synth-report`. gcd @1.1 ns: 2489 µm², 253 cells, 35 FF, WNS −2.76 ns (before
  resizing; post-route was −2.45). fw-des: `syn/sky130/flow.yaml` (fragment),
  one SDC for all rows (`constraint.sdc`: period from `clock_period_ps`, 20% I/O
  delays, no clock latency), and `Sv2v` (`syn/sky130/sv2v.py`): every row goes
  through sv2v first, because yosys's reader rejects `module m import pkg::*;`.
  (The log's "fw-des yosys has no slang plugin" was a misdiagnosis: edapack
  yosys 0.71 has `read_slang` built in; liborfs's `synth_preamble.tcl` ran an
  unconditional `plugin -i slang`, fixed 2026-12-04 with upstream ORFS's
  `[info commands read_slang]` guard. `SYNTH_HDL_FRONTEND=slang` now works on
  the raw SV sources; the rows still use sv2v so the numbers stay comparable.)
  `dfm run sky130-ref-ao-report`
  (~3 s synth): ref-ao @5 ns 18212 µm², 1869 cells, 255 FF (= ECP5), WNS −1.53 ns,
  achieved 6.53 ns (reg-to-reg min period 5.95 ns; the rest is I/O delay).

- 2026-12-04 L3: `orfs.Power` (liborfs `orfs_power.py`, flow.dv; unit tests
  `tests/unit/test_power.py`). After Finish it loads `6_final.odb` +
  `6_1_fill.sdc`, reads `6_final.spef` (OpenRCX; sky130hd has RCX rules) with
  propagated clocks; after any other stage, that stage's odb/sdc, no
  parasitics. VCD from param `vcd` or an input FileSet of filetype `vcd`,
  `read_vcd -scope`; no VCD → OpenSTA default activity, labelled in
  `power.json` (internal/switching/leakage/total W, per group, pin annotation
  counts). Also fixed liborfs `orfs_log_parser` (`TaskMarkerLoc(path=)`: any
  OpenROAD warning crashed the task). gcd example: `src/gcd_tb.v`, `power`,
  `power-vcd`. gcd @1.1 ns routed: 5.02 mW default activity, 3.18 mW with the
  bench VCD (50 GCDs), leakage 1.8 nW.
  **VCD source (decided):** RTL VCD from the design's own bench, clock at the
  SDC period (OpenSTA turns toggle counts into rates with VCD time). A
  gate-level VCD isn't possible as shipped: the sky130hd platform has no
  `sky130_fd_sc_hd` functional models (only cells_{adders,latch,clkgate}_hd.v
  mapping files). The RTL VCD annotates only names that survive synthesis
  (ports, some register nets: gcd 112 of 1276 pins); OpenSTA propagates the
  rest from those. Labelled "vcd (RTL)" with the pin counts. For fw-des rows:
  the same workload for every row (the 652-block `des_rv_smoke_tb` vectors),
  Verilator `--trace`, scope = the DUT instance; also report energy per block
  (power x period x cycles per block), since shapes differ in rate.

- 2026-12-04 L4: `orfs.Compare` (liborfs `orfs_compare.py`, flow.dv; unit tests
  `tests/unit/test_compare.py`). Consumes `orfsQoR` and `orfsPower` FileSets;
  one row per (name, clock target), QoR and power merged; param `rows` (list of
  maps `{task, name, role, cycles_per_block, source_lines}`, `task` = producing
  task) and `noise_pct` (5). Adds fmax, Mblk/s, area-time (µm²·ns/block), deltas
  vs the reference at the same (else nearest) clock, `~` under noise, and flags
  rows whose platform/liberty/tools/settings differ from the reference's.
  Writes compare.json/.md/.csv (CSV = the curve). Example
  `examples/gcd_compare_sky130hd` (gcd at 1.1/2/4 ns + routed power-vcd).
  Two liborfs fixes found on the way: (1) `orfs.SynthReport` took the target
  from `clock_period_ps` even when the SDC fixes its own period (gcd's does):
  it now reads the period from the loaded SDC's real clock and warns on a
  mismatch; (2) `orfs.Synth` never wrote ORFS's `clock_period.txt`
  (`SDC_FILE_CLOCK_PERIOD`), so abc got no `-D`; it does now.
  **Finding for D1:** even with `-D`, ORFS synthesis is clock-independent:
  `abc_speed.script` has no `{D}` and yosys adds no buffering/sizing with a
  custom script. gcd's netlist is byte-identical at 1.1/2/4 ns (2489 µm²,
  achieved 3.86 ns). So a tier-A clock grid gives one row per design; the
  clock only matters from floorplan repair on (tier B). D1 should run tier A at
  one clock per row and leave the grid to D2. ref-ao row unchanged (18212 µm²).

- 2026-12-04 M1: `orfs.GenerateRam` (liborfs `orfs_generate_ram.py`, flow.dv;
  unit tests `tests/unit/test_generate_ram.py`; example `examples/ram_sky130hd`,
  `dfm run rams`, ~17 s for both). Needs only the platform: OpenROAD
  `generate_ram` with the platform's liberty/LEFs, tap and filler cells from
  config.mk, sky130 layer settings from OpenROAD's own sky130hd ram test
  (`met1 0.48`, `met2 0.48 40`, `met3 0.48 20`). Works on ORFS 195e64c's
  platform with openroad-bin 26Q4 (no newer ORFS needed). Writes `<name>.lef`
  (abstract), `<name>.lib` (OpenSTA `write_timing_model`: setup/hold on
  D/addr_w/we vs clk, addr_r→Q combinational), `<name>.v` (gate netlist),
  `<name>_beh.v`, `.def`/`.odb`, `ram.json`. **No GDS** (OpenROAD can't write
  it; KLayout from the DEF would be needed for Finish with a macro: M2).
  liborfs has no ADDITIONAL_LEFS/LIBS plumbing yet; that is M2's work.
  32x64 1W1R, asynchronous tristate read (ebufn per bit), sky130hd tt, no parasitics:

  | storage | die µm² | µm²/bit (die) | logic µm² | read addr→Q | write setup | leakage |
  |---|---|---|---|---|---|---|
  | FF (dfxtp_1) | 69 119 (770×90) | 33.7 | 64 499 | 3.32 ns | 176 ps | 25.4 nW |
  | latch (dlxtp_1) | 58 549 (652×90) | 28.6 | 54 250 | 3.32 ns | 288 ps | 24.3 nW |

  Latch storage is 15% smaller. For scale: ref-ao's whole core is 18 212 µm²
  after synthesis. A flip-flop FIFO of the same size through Synth is M3's first row.

- 2026-12-04 M2: OpenRAM sky130ram macros work on ORFS 195e64c (no newer ORFS).
  Task `orfs.sky130hd.SramMacro` (param `macro`) emits `orfsMacro` FileSets
  (LEF/LIB/GDS, `sram_pdn.tcl`, `sram_tapcell.tcl`) that `orfs.DesignConfig`
  turns into ADDITIONAL_LEFS/LIBS/GDS, PDN_TCL and TAPCELL_TCL; Floorplan has
  `macro_place_halo`. Example `examples/sram_sky130hd` (`dfm run -f finish`
  ~40 s, then `dfm run power`): a 1-write/1-read wrapper over
  `sky130_sram_1rw1r_44x64_8` reaches Finish, including the power-grid check.
  Two fixes were needed: (1) the macro LEFs have 132 overlapping vdd/gnd pad
  pairs; `build_platform.py` now drops both pads of each pair; (2) pdngen
  extended macro met3 pads onto core met4 stripes near the macro (wrong net):
  `sram_tapcell.tcl` cuts rows 10 µm from the macro and the macro PDN grid has
  a 10 µm halo (placement halo also 10 µm).

  | item | value |
  |---|---|
  | macro | 105 707 µm² (445.24 × 237.415 µm), 10 µm halo |
  | standard cells | 2 216 µm² |
  | WNS at 20 ns | +4.13 ns (uncalibrated generator .lib) |
  | power, default activity | 2.18 mW total, macro 2.09 mW (uncalibrated generator .lib) |

  SRAM timing and power come from the OpenRAM generator's .lib, which is not
  calibrated to silicon: every table that quotes them says so.

## §1 Layering (decided)

- **`dv-flow-liborfs`** (github.com/dv-flow/dv-flow-liborfs) measures and
  compares. It already has `orfs.DesignConfig`, `Synth`, `Floorplan`,
  `Place`, `CTS`, `GlobalRoute`, `Route`, `Finish`, `MetricsCheck`, `GDS`
  and `DRC`, a metrics/log parser, and OpenROAD as a prebuilt binary
  (`openroad-bin` from EDAPack via ivpm, so no Docker). Platforms are
  separate packages copied from ORFS at build time; only nangate45 exists.
- The QoR comparison is a **task in liborfs**, not a separate library. Its
  per-row JSON is back-end neutral, so a libsynth/ECP5 row could use it
  later.
- **liborfs measures; it doesn't check.** Each design's flow makes
  measurement depend on its own bench and equivalence tasks.
- **liborfs measures a declared grid; it doesn't search.** Rows × clock
  targets are listed in the design's `flow.yaml`. Choosing variants is the
  portfolio engine's job (Zuspec), later.
- **fw-des** declares its rows, bench and clock grid in a new
  `syn/sky130.yaml` (or a section of `syn/flow.yaml`). The ECP5 flow stays
  as it is.

## §2 Fairness rules (enforced by the flow, not by hand)

- Hold fixed for every row: liborfs, ORFS and openroad-bin versions; the
  corner (tt_025C_1v80); I/O delays; `CORE_UTILIZATION`; `PLACE_DENSITY`.
  Record all of them in each row's JSON.
- Every row, the references included, goes through the same `orfs.Synth`
  script.
- Clock targets come from our SDC grid; don't use ORFS's stock targets.
- Report: synth cell area, post-route instance area (not die area),
  flip-flop count, achieved period (target − WNS), cycles per block,
  throughput (blocks/s) and area-time.
- Treat deltas under about 5% as noise. Clock-tree and hold buffers dominate
  small blocks.
- Power: leakage, plus dynamic power from the same bench workload for every
  row, labeled relative.

## §3 Steps

### S0. Setup

- Add `dv-flow-liborfs` (and, from L1, `dv-flow-liborfs-sky130hd`) to
  fw-des's `ivpm.yaml` `dev` dep set. Make it a git checkout in
  `packages/` so it can be edited there.
- Run `ivpm update`. That fetches `openroad-bin` and the ORFS clone that
  liborfs depends on.
- Run liborfs's `examples/gcd_nangate45` (or its test) from the packet.
- If `openroad-bin` doesn't work on this host, record why. The fallback is
  conda `litex-hub/openroad`; the last resort is the `openroad/orfs` Docker
  image, which Docker 29.6 on this host can run.
- **Exit:** gcd nangate45 reaches `Finish` and produces its metrics.

### L1. sky130hd platform package

- Create `packages/dv-flow-liborfs-sky130hd` in the liborfs repo, mirroring
  `dv-flow-liborfs-nangate45`: a `build_platform.py` that copies ORFS
  `flow/platforms/sky130hd`, `platform.py`, and `flow.dv` exposing
  `orfs.sky130hd.Platform`.
- Add a `gcd_sky130hd` example and test.
- **Exit:** gcd on sky130hd reaches `Finish`. The cell count is near ORFS's
  own gcd (about 550 cells after placement). Use that as a sanity check, not
  a pass threshold.

### L2. Tier A: post-synthesis report task

- Add a liborfs task (suggested name `orfs.SynthReport`). It runs OpenSTA
  inside `openroad` on `Synth`'s netlist and SDC, with the platform liberty
  files, at the design's clock.
- It writes `qor.json` with: design, clock target (ps), cell area (µm²),
  cell count, flip-flop count, WNS, TNS, achieved period, tool versions and
  settings.
- It must run in seconds on DES-sized designs.
- **Exit:** gcd and fw-des ref-ao produce `qor.json`. Unit tests in liborfs's
  `tests/`.

### L3. Power task

- Add `orfs.Power`. It reads the routed design (`6_final.odb` + SPEF) and a
  VCD with `read_vcd -scope`, then runs `report_power`. It writes leakage,
  internal, switching and total power into the row's JSON.
- **Decide (record in §0):** where the VCD comes from.
  - Preferred: simulate the final netlist with the design's bench, using
    sky130 cell functional models. Check what ORFS's sky130hd platform
    ships and what Verilator or iverilog accept.
  - Fallback: an RTL VCD that annotates ports and flip-flops only, with
    OpenSTA propagating the rest. Label it as such.
- **Exit:** gcd with a small VCD; numbers in the JSON; the method recorded.

### L4. Compare (QoR) task

- Add `orfs.Compare`. It takes several rows' `qor.json` plus per-row
  metadata (name, role: reference or variant, cycles per block, source
  lines if given).
- It writes `compare.json`, `compare.md` (one row per design × clock target,
  with the reference marked) and a CSV for the curve. A PNG plot is
  optional.
- It flags rows whose fixed settings or tool versions differ (§2), and
  marks deltas under the noise threshold.
- Keep the schema back-end neutral: no ORFS-specific field names.
- **Exit:** gcd at three clock targets compared; unit tests.

### M1. Standard-cell RAM task (owner addition, 2026-12-04)

Decision and rationale: fw-hdl-sync `docs/design/memory-implementations.md`.
- Add `orfs.GenerateRam`: wrap OpenROAD `generate_ram` (in openroad-bin 26Q4;
  `help generate_ram` lists the options). Outputs LEF, LIB, behavioral
  Verilog and GDS, plus the settings in JSON.
- **Exit:** a 32x64 one-write/one-read RAM generated on sky130hd, with
  flip-flop and with latch storage.

### M2. OpenRAM macro support

- The pre-built OpenRAM macros in ORFS `flow/platforms/sky130ram`
  (`sky130_sram_1rw1r_{44x64,80x64,64x256,128x256}_8`), as a
  `dv-flow-liborfs-sky130ram` package or part of sky130hd.
- Wire them through Synth (black box), Floorplan (macro placement, halo) and
  STA/power (additional LEF/LIB). Check against the ORFS 195e64c scripts;
  stop and report if it needs a newer ORFS.
- **Exit:** a small wrapper using one macro reaches Finish.

### M3. Memory crossover study

- liborfs example `memory_crossover_sky130hd`: a one-write/one-read wrapper;
  depth 16-1024 x width 8/32/64, capped at 4 KB.
- Rows: flip-flops / generate_ram FF storage / generate_ram latch storage /
  OpenRAM where a macro fits (record unused capacity).
- Report area per bit, access time, leakage and dynamic power at a fixed
  pattern, and the crossover sizes. Macro area incl. halo separate from logic
  area, plus a total; core utilization on standard cells only.
- **Exit:** result table in fw-hdl-sync `docs/design/memory-crossover-sky130.md`.

Order: L4, then M1-M3, then D1; D2b after D2.

### D1. fw-des rows through tier A

- **Rows** (reuse the existing source and lowering tasks in `syn/flow.yaml`
  and `src/`):
  - references: ref-ao, ref-po, bare-ao, bare-po;
  - variants: rpc1 (default: optimizer on, fix 3c on), rpc2, rpc4, rpc8,
    rpc0-pl9-skid, q1-round;
  - the XLS rows where they exist.
- **ref-po on ASIC:** there is no LUT-RAM, so its 32×64 FIFO lands in
  flip-flops; ref-po and ref-po-ff are the same row. Note this in the
  write-up. An SRAM-macro variant is a later step, not this plan.
- **Clock grid:** first find where ref-ao and rpc1 close on sky130 (one coarse
  run). Then pick about 5 targets spanning loose to failing. Use the same
  grid for every row.
- Each row depends on its existing equivalence task (`eq`, `rtl-eq`,
  `rtl-eq-pl`) passing.
- Root task `syn-sky130` → `orfs.Compare`.
- **Exit:** `dfm run -j 4 syn-sky130` produces the table. Compare its
  rankings with ECP5 (`syn/comparison.md`) and record agreement and
  disagreement in §0.

### D2. Tier B and power at the reference points

- Run full place-and-route at each reference's own shape and a common clock
  target:
  - ref-ao vs rpc1;
  - ref-po vs rpc0-pl9-skid;
  - bare-ao and bare-po as floors.
- Use a fixed `CORE_UTILIZATION`. Repeat the headline pairs at two or three
  utilization values and report the median.
- Power from the same 652-block workload (`des_rv_smoke_tb` vectors) for
  every row.
- **Exit:** a `compare.md` with post-route area, achieved period and power
  for the pairs.

### D2b. ref-po's FIFO three ways

- ref-po's 32x64 FIFO as flip-flops (the current ASIC default),
  `generate_ram`, and the nearest OpenRAM macro (oversized: say so). Swap by
  a wrapper module per rung; no fw-hdl library work.
- Rows next to ref-po and rpc0-pl9-skid in D2, so ref-po gets a fair ASIC
  equivalent of its ECP5 LUT-RAM.

### D3. Write-up

- Write `syn/comparison-sky130.md` in the style of `syn/comparison.md`:
  - the tables;
  - verdict by axis;
  - where we lose;
  - the ECP5 vs sky130 ranking comparison;
  - the exact versions and settings.
- Link it from README.
- Note any sky130 mismatch in zuspec-synth's shape choices. They come from
  ECP5 delay models (`charact-ecp5`), for example the pipeline cut at 9 ns.
- **Exit:** the document exists, and the numbers regenerate from
  `dfm run syn-sky130`.

### D4. (Stretch: ask the owner first) sky130 delay models

If D3 shows that the ECP5-characterized shape choices are wrong for sky130,
scope a `charact-sky130` equivalent to `charact-ecp5` so that goal-derived
shapes (Q6) work on sky130. Write the scope into §0 and stop for the owner;
don't implement it.

## §5 TODO (after this project)

- Library characterizer like Google XLS's delay-model generator: sweep each operator over sizes through
  synthesis + STA on any ORFS platform/corner and write a zuspec-synth DelayModel. Supersedes a sky130-only
  `charact` (D4). Owner request 2026-12-04; not started.

## §4 Working rules

- Run tools with `direnv exec . <cmd>`. Send logs to files and quote only
  summaries.
- **Don't commit or push** in fw-des or liborfs. Leave changes in the
  working trees for the owner to review. Upstream liborfs changes go to
  github.com/dv-flow/dv-flow-liborfs only when the owner says so.
- Never commit vendor tool output. ORFS, OpenROAD and sky130 are open, but
  keep run directories out of git anyway.
- Update §0 as each step finishes, so a fresh session can resume from this
  file alone.
- Stop and report on:
  - an install that fails both openroad-bin and conda;
  - an equivalence failure on any row;
  - sky130 rankings that contradict ECP5 in a way the write-up can't
    explain.
