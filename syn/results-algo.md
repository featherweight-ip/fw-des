# Synthesis algorithms: results by step

One row per step of [synthesis-algorithms-plan.md](../synthesis-algorithms-plan.md)
(§2.4). Flow: `dfm run -f -j 4 syn-algo` (and `syn-algo-fixoff`), then
`python3 syn/qor_table.py --step <id> [--fixoff]`. yosys `synth_lattice -family
ecp5`, nextpnr-ecp5 LFE5U-85F CABGA381, speed 6 and 8, seeds 1-3, median Fmax.
Cells are LUT4 / FF / Fmax MHz speed 6 / speed 8. Lowering is Elaborate +
EmitSV wall seconds from dfm's trace. Raw output:
`rundir/org.fwip.des.syn-algo-<design>-pnr/pnr.json`.

Gates (§2): L = lockstep benches (`rtl-eq`, `rtl-eq-opt`, `rtl-eq-fixoff`);
U = zuspec-synth unit suite, failed / errors (the P0 counts are the baseline:
the suite has known failures); E = per-pass equivalence (from A0a).

| step | rpc1 | rpc1-opt | rpc4 | rpc0 | lowering s | L | U | E | note |
|---|---|---|---|---|---|---|---|---|---|
| P0 | 845/136/111.3/144.6 | 761/131/118.2/155.5 | 2343/135/48.2/60.7 | 10428/68/164.6/194.4 | rpc1 0.5, rpc1-opt 1.2, rpc4 0.7, rpc0 1.1 | 18/18, opt 3/3 | 79 / 97 | - | baseline, all Q3 fixes on |

## P0: baseline

The whole corpus (`dfm run -f -j 4 syn-algo`, all Q3 fixes on):

| design | LUT4 | FF | CCU2C | Fmax s6 | Fmax s8 | cycles a block | lowering s |
|---|---|---|---|---|---|---|---|
| rpc1 | 845 | 136 | 3 | 111.3 | 144.6 | 17 | 0.5 |
| rpc1-opt | 761 | 131 | 2 | 118.2 | 155.5 | 17 | 1.2 |
| rpc2 | 1104 | 135 | 6 | 78.8 | 103.4 | 9 | 0.5 |
| rpc4 | 2343 | 135 | 12 | 48.2 | 60.7 | 5 | 0.7 |
| rpc8 | 5764 | 133 | 24 | 24.8 | 31.3 | 3 | 1.0 |
| rpc0 | 10428 | 68 | 0 | 164.6 | 194.4 | 2 | 1.1 |
| q1-iter | 864 | 125 | 1 | 110.3 | 144.0 | 17 | - |

- rpc1 and rpc1-opt equal [results-q3.md](results-q3.md)'s q3-rpc1 and
  q3-rpc1-opt exactly, so the fix flags (all on) change nothing.
- rpc0 is 10428 LUT4, against Q2's 11925: the Q3 lowering changed it too.
  Its yosys run took 3599 s (ABC9 most of it); the whole `syn-algo` run is
  about an hour, nearly all of it rpc0.
- Cycles a block for rpc2/4/8 are 16 / N + 1, not measured on the benches.
- T for rpc0 with the optimizer on (`rtl-emit-rpc0-opt`): did not finish in
  9 min (`dfm run -f rtl-emit-rpc0-opt`, killed at the cap). Q2 recorded that
  it didn't finish in 25 min.

### Each Q3 fix off in turn (§1.2)

`dfm run -f -j 4 syn-algo-fixoff`; rpc1 with one fix off (EmitSV
`run_q3_fix_off`). Every one passes its lockstep bench (`rtl-eq-fixoff`, 6/6).

| fix off | LUT4 | FF | Fmax s6 | Fmax s8 | lowering s |
|---|---|---|---|---|---|
| none (rpc1) | 845 | 136 | 111.3 | 144.6 | 0.5 |
| 1a: the index's step ahead of the tick | 1222 | 136 | 103.7 | 137.4 | 0.3 |
| 1b: table read at `16 - i` folded into a table on `i` | 799 | 136 | 104.1 | 142.6 | 0.4 |
| 2: no queue on the get port; put's item from `lr` | 1266 | 322 | 95.7 | 124.3 | 0.4 |
| 3a: the index's start ahead of the get's wait | 654 | 136 | 110.6 | 143.4 | 0.3 |
| 3b: values of the index alone in registers | 661 | 132 | 108.7 | 142.2 | 0.4 |
| 3c: a register holds where its value is never read | 1031 | 136 | 111.3 | 135.7 | 0.4 |

- 1a, 2 and 3c each cost area when off: 2 the most (+50% LUT4, +186 FF,
  the queue), then 1a (+45%) and 3c (+22%). These are what the general
  passes must recover.
- 1b, 3a and 3b are *smaller* with the fix off (-5%, -23%, -22% LUT4) at
  about the same Fmax (1b off is -6% at speed 6). In Q3 each was added on
  top of the earlier ones and reduced LUT4 then (3a 910 to 831, 3b 831 to
  799); off one at a time with all the others on, they cost area. Either
  the fixes interact, or it is ABC: the ±10% noise band covers 1b, not 3a
  or 3b. Not yet explained; to look at in G1 (keep or retire).

## V1a: dv-solve on the DES next-state cones

`python syn/solve_cones.py --design <d> [--opt] --timeout 120` (after
`dfm run rtl-elab-<d>`): each register's next-state cone (reset included,
registers cut into free inputs, wires as definition facts) is encoded with
`zuspec.synth.solve` and checked on dv-solve 0.5.0, one fresh problem per
cone. Every cone is `sat`, as it must be; none ran out of budget.

| netlist | cones | bits | term nodes | total s | max s (cone) |
|---|---|---|---|---|---|
| rpc1 | 11 | 254 | 1587 | 0.04 | 0.010 (run_lr) |
| rpc1-opt | 9 | 252 | 1539 | 0.04 | 0.010 (run_lr) |
| rpc2 | 10 | 253 | 2341 | 0.07 | 0.033 (run_lr) |
| rpc2-opt | 8 | 251 | 2183 | 0.05 | 0.025 (run_lr) |
| rpc4 | 10 | 253 | 4097 | 0.27 | 0.231 (run_lr) |
| rpc4-opt | 7 | 250 | 3547 | 0.19 | 0.168 (run_lr) |
| rpc8 | 10 | 253 | 7497 | 1.57 | 1.517 (run_lr) |
| rpc8-opt | 6 | 245 | 5697 | 0.95 | 0.918 (run_lr) |
| rpc0 | 4 | 68 | 10286 | 5.42 | 5.410 (run_lr) |
| rpc0-opt | - | - | - | - | the optimizer did not finish in 280 s |

- Satisfiability of a cone alone is easy: time grows with the rounds per
  cycle (the `lr` cone holds them all), about 2.5x per doubling up to rpc8,
  then 5.4 s for rpc0's 16 rounds. That is T's first data point: an
  equivalence question over a whole rpc0 cone will cost more than this.
- Each check rebuilds and bit-blasts its problem (dv-solve 0.5.0 has no
  assumptions on `check`), so the times include encoding.

## V1b: seqcorr and obsmerge on dv-solve

`direnv exec . python syn/sat_backend.py --design <d>` (fw-des root): the
whole `emit_sv` with the optimizer, once per backend in its own process
(`ZS_SAT_SOLVER`); optimizer wall time and a hash of the emitted SV.

| design | pysat optimize (s) | dv-solve optimize (s) | SV sha256 (both) |
|---|---|---|---|
| rpc1 | 0.78 | 0.92 | af3469f02b129c1d |
| rpc4 | 2.54 | 3.22 | d48d352bbc30dfcc |
| rpc8 | 23.8 | 9.4 | 9a2a605e1aab3e64 |

- Same netlists from both backends on every design (Q not needed).
  rpc8 order swapped and rerun: same times, so not a warm-up effect.
- seqcorr needs 2 SAT iterations on each design (base + induction); most of
  the optimizer's time is simulation and the AIG, not SAT. dv-solve rebuilds
  its problem per `solve`, so a pass with many SAT calls (obsmerge on a big
  design) may show the cost of no incremental check; not measured on DES
  (obsmerge is off in the DES flows).
- `dfm run -f -j 4 rtl-eq-opt` with dv-solve as default: all pass.
- rpc0 not run: its optimizer did not finish in 280 s with pysat (P0, V1a);
  with dv-solve not tried.

## A0a: every optimizer pass checked on DES

`direnv exec . python rundir/a0a_verify.py <design> [--bug coi]` (logs
`rundir/a0a_verify_<design>.log`): the EmitSV run with `run_optimize` (the
netlist of the `rtl-<d>-opt` views) under `equiv.verify_passes()`. coi and
reg_corr/seq_const are checked by the one-step miter (substitutions proved by
induction); seqcorr by `check_bounded`, 8 cycles out of reset, one solver
check per cycle (proven cycles become facts for the next).

| design | pass | points | check (s) | result | optimize with checks (s) |
|---|---|---|---|---|---|
| rpc1 (= rpc1-opt) | coi | 15 | 0.01 | equal | 4.0 |
| rpc1 | seqcorr | 32 | 3.0 | equal, 8/8 cycles | |
| rpc4 (= rpc4-opt) | coi | 15 | 0.06 | equal | 62 |
| rpc4 | seqcorr | 40 | 58.7 | equal, 8/8 cycles | |

- rpc4 seqcorr with one check for all 8 cycles: unknown after 302 s. Cycle by
  cycle: 58.7 s, and a spent budget still reports the cycles reached.
- reg_corr / seq_const made no change on rpc1 and rpc4 (not checked: a pass
  that changed nothing is skipped).
- Seeded bug (`--bug coi`: after the first coi, the top bit of the widest
  register `run_r`'s next value is flipped): E catches it in the coi check,
  0.01 s, point `reg run_r[120:120]`, counterexample all zero. L also fails:
  `rundir/a0a_bug_sv.py` emits the same bug (checks off) into fw_des.sv;
  swapped into rtl-emit-rpc1-opt's output, `dfm run rtl-eq-ao-rpc1-opt`
  fails (`A rsp 0: known answer 0000000000000000, got 48de42649e487d27`);
  restored, `dfm run -f rtl-eq-ao-rpc1-opt` passes again.
- Flipping bit 0 instead is not a bug: E says equal, and the emitted SV is
  byte-identical (coi already treats that bit as dead).
- q1-round (`q1-top`) and q1-f: a `comb()` component, no `run()`, so the
  netlist optimizer does not run on them (nothing to check today).
- zuspec-synth `tests/test_proc_*.py` with `ZSP_VERIFY_PASSES=1`: 279 pass,
  95 s (63 s without).

## Z1b: facts carried down, and checked

`direnv exec . python syn/check_facts.py --design <d> [--opt] [-k 8]`
(zuspec-synth `proc/facts.py` `check_facts`). Logs: rundir/z1b_facts_*.log.

| Design | Facts | Proved (induction) | Bounded | Present | Skipped | Time |
|---|---|---|---|---|---|---|
| rpc1 | 9 | 5 (codes, 4 width) | 1 (`run_i` range [0,16]) | 2 (req, rsp) | 1 (observe) | 0.3 s |
| rpc1 --opt | 6 | 3 | 0 (range pruned with its register) | 2 | 1 | 0.0 s |
| rpc4 | 9 | 5 | 1 | 2 | 1 | 6.7 s |
| rpc4 --opt | 6 | 3 | 0 | 2 | 1 | 0.0 s |

- `run_i`'s range is not inductive by itself (it holds only with the
  state); bounded to 8, 20 and 40 cycles on rpc1 (0.3, 1.8, 8.1 s).
- SV gate: `dfm run -f -j 4 rtl-eq` rc=0; all 39 rtl-emit SV files
  byte-identical to the Z1b.1 reference (rundir/z1b3_md5.txt vs
  z1b_md5b_on.txt).
- fw-hdl-fe-sv suite after Z1b's `set_flags` fix: 537 passed, 7 skipped.

## Z1c: lowering as stages, optimizer budget

rpc0 with the optimizer on (`rtl-emit-rpc0-opt`) never finished before
(killed at 9 min, P0). With `run_optimize_budget_s: 60` (src/rtl/flow.yaml)
it does. Measured in-process with `rundir/z1c3_diag.py <budget>`
(stage times through `RunLowerOptions.check`):

| budget | lower | optimize stops in | register bits | lowering s |
|---|---|---|---|---|
| 0 | 0.4 s | fixpoint (at once) | 68 -> 68 | 1.0 |
| 60 s | 0.4 s | a seqcorr SAT call | 68 -> 67 | 61.1 |
| 240 s | 0.4 s | a seqcorr SAT call | 68 -> 67 | 241.0 |

- One seqcorr SAT call on rpc0 runs for minutes (dv-solve, native, not
  interruptible). Under a budget, `solve.cnf` now runs each dv-solve check
  in a forked child killed at the deadline (`budget.remaining()`); without
  a budget the path is unchanged.
- `dfm run -f rtl-eq-spl-rpc0-opt-img` passes (rc=0) with the 60 s view.
- SV gate: `dfm run -f -j 4 rtl-eq` rc=0; the 39 rtl-emit SV files are
  byte-identical to rundir/z1b3_md5.txt; rpc0-opt's 3 files are new
  (rundir/z1c3_md5.txt).
- The yosys row for rpc0-opt is not run (rpc0 synth ~1 h, and the netlist
  differs from rpc0 by one register bit).

## A0b: fuzzing the lowering

Random processes (zuspec-synth `tests/gen/procs.py`) lowered every way and
checked against the as-written lowering (`tests/test_fuzz_procs.py`; docs:
zuspec-synth `docs/optimizer.rst` "Fuzzing the lowering").

Feature coverage: seeds 0-199 out of 200 whose design uses each feature
(`features_of`; `direnv exec . python rundir/a0b5_cov.py 200` from fw-des root):

| feature | default | pins=False | des | des, pins=False |
|---|---|---|---|---|
| assign | 178 | 178 | 178 | 185 |
| if | 85 | 97 | 64 | 84 |
| tick | 110 | 127 | 80 | 97 |
| await_pin | 79 | 0 | 49 | 0 |
| trip_loop | 73 | 92 | 55 | 68 |
| wait_loop | 54 | 78 | 54 | 62 |
| break | 23 | 45 | 16 | 21 |
| continue | 14 | 41 | 13 | 18 |
| pin_get | 148 | 0 | 131 | 0 |
| pin_put | 83 | 0 | 60 | 0 |
| get | 120 | 145 | 111 | 123 |
| put | 125 | 200 | 112 | 200 |
| nb | 88 | 92 | 76 | 83 |
| queue | 73 | 73 | 73 | 73 |
| trip16 (DES round loop) | 0 | 0 | 35 | 39 |
| table (S-box read) | 0 | 0 | 103 | 105 |
| rotate56 (key schedule) | 0 | 0 | 70 | 91 |

Sweeps (`rundir/a0b4_sweep.py`, 8 shards):

- des off, seeds 20-219: 400/400 pass (~5 min).
- des on, seeds 0-199: 399/400; seed 41 (cycle-exact) failed with
  `SeqCorrError: unknown signal r0`: `_coi` had made r0 constant (no needed
  bit), `_drop_const_regs` removed it, but o_data and r1 still read r0
  through bits nothing needs (bit 10 of an add whose operand's bit 12 is
  r0). Fix: `_drop_const_regs` substitutes the constant for the dropped
  registers' reads. Seed 41 (des) is a regression in the test. DES SV
  unchanged (39 md5), rtl-eq rc=0.

## A0c: per-pass log on DES

`rundir/org.fwip.des.rtl-emit-<d>-opt/opt-passes.jsonl` (EmitSV with
run_optimize; one JSON line per pass application). Summed per pass name
(apps = applications, changed = applications that changed the netlist,
nodes = nodes removed; no pass removes a register bit on either design):

| design | pass | apps | changed | seconds | nodes |
|---|---|---|---|---|---|
| rpc1-opt | seq_const | 3 | 0 | 0.003 | 0 |
| rpc1-opt | reg_corr | 3 | 0 | 0.023 | 0 |
| rpc1-opt | coi | 3 | 1 | 0.010 | 4 |
| rpc1-opt | drop_const_regs | 1 | 0 | 0.000 | 0 |
| rpc1-opt | seqcorr | 1 | 1 | 0.861 | 42 |
| rpc4-opt | seq_const | 3 | 0 | 0.005 | 0 |
| rpc4-opt | reg_corr | 3 | 0 | 0.040 | 0 |
| rpc4-opt | coi | 3 | 1 | 0.185 | 4 |
| rpc4-opt | drop_const_regs | 1 | 0 | 0.000 | 0 |
| rpc4-opt | seqcorr | 1 | 1 | 2.684 | 538 |

Totals: rpc1-opt 1461 -> 1415 nodes, 254 reg bits, 0.90 s; rpc4-opt 4003 ->
3461 nodes, 253 reg bits, 2.91 s. One process (`fw_des_run`) each.

For A6a: on DES only `seqcorr` does real work (and takes ~95% of the time);
`coi` removes 4 nodes once; `seq_const`, `reg_corr` and `drop_const_regs`
never change DES. So reordering today's passes will not help; gains have to
come from new analyses (A1 on). (Guess, not checked: the Q3 hand fixes
already remove what the cheap passes would find.)

Bisection (`python syn/qor_table.py --bisect rpc1`): no pass breaks rpc1
(~6 s); with `coi` seeded wrong (rundir/a0c3_seeded.py) it names pass 6
(coi) in 6 runs.

## A1: shared analyses on DES

`python syn/analysis_time.py --design <d> [--opt] [--budget s]`: fresh
`AnalysisManager` seeded from the netlist's facts; `union` and `bit_count`
asked for every subterm of every register next-state, wire and output.
Times are for the analyses only (capture = lowering/optimizing the design).

| netlist | regs | terms | range/codes facts | analyses (s) | capture (s) |
|---|---|---|---|---|---|
| rpc1 | 11 | 1485 | 2 | 0.002 | 0.5 |
| rpc1-opt | 9 | 1438 | 1 | 0.002 | 1.4 |
| rpc0 | 4 | 10277 | 1 | 0.018 | 1.2 |
| rpc0-opt (60 s budget) | 3 | 10276 | 1 | 0.016 | 61.3 |

Well inside the plan's target (rpc0 under 30 s): the analyses are linear in
the terms and need no solver.

Round index on rpc1: register `run_i`, 5 bits, fact `range (0, 16, 1)`
(assumed, from the front end). The analyses give `intervals(run_i) = (0, 16)`,
`bit_count = 5`, and `run_i + 1` in (1, 17). The plan expected `[0, 15]`; the
netlist holds the loop's exit value 16, so `[0, 15]` is true only where a term
is guarded by the loop test. The analyses are not path-sensitive, so they do
not find it; that is A3's "narrowing from context". The 1-bit index tests are
registers `run_i_sh0..3` (1 bit each, `bit_count = 1`). rpc1-opt has no
range fact left (not checked why; guess: seqcorr rewrites `run_i` and the fact
is not carried over), and rpc0 is fully unrolled, with no index register.

## A6a: optimizer profile

`python syn/profile_opt.py --design <d> [--budget s]`: lowering + `optimize`
under cProfile (`capture_netlists(d, True, budget_s)`), after a plain
lowering for reference. Output: `rundir/a6a_<d>.{prof,txt,passes.jsonl}`.

| design | lower (s) | optimize (s) | seqcorr (s) | of which SAT (s) | simulate (s) | correspond own (s) | coi x2 (s) |
|---|---|---|---|---|---|---|---|
| rpc4 (finishes) | 0.8 | 5.2 | 4.26 | 1.15 (2 solves) | 0.93 (1001 steps) | 1.19 | 0.43 |
| rpc0 (480 s budget, stopped) | 1.2 | 480.2 | 477.95 | 469.0 (1 solve, not done) | 3.0 (1001 steps) | 3.7 | 1.77 |

Per pass (ZSP_PASS_LOG): on both designs every pass except seqcorr takes
under 1 s (seq_const ms, reg_corr 0.1 s, coi 0.2-0.9 s). rpc4's seqcorr
merges (3999 -> 3461 nodes); rpc0's is stopped by the budget with no change.

Where rpc0's time goes: 469 of 480 s is one call, `cnf.solve` in seqcorr's
`fixpoint(False)` (the base case), waiting on the dv-solve child process
(`select.select`). It is the first SAT query: every candidate pair from
simulation is one miter, all ORed into a single clause over the whole
10264-node netlist (DES fully unrolled, 16 rounds), so the solver must refute
all deep XOR equalities at once. Python structures (term hashing, mark_term,
substitution, flattening) total under 10 s on rpc0 and ~2 s on rpc4.

Decision for A6b: the time is SAT on one monolithic query, as the roadmap
assumed; Python performance is not the bottleneck (roadmap §6 risk note
unchanged). A6b builds first: per-class SAT checks in topological order
(fraig-style: prove a pair on its cones, merge it, so later cones are
smaller), a per-class conflict/time budget where an unproved pair is just
dropped (sound), and the same per-pair scheme for the induction step.
Not measured (guess): how many candidate pairs the rpc0 base query holds.

## A6b.1: per-pair proving in seqcorr

zuspec-synth `proc/seqcorr.py` `correspond(prove="pair")` (default; `"single"`
or `ZS_SEQCORR_PROVE=single` is the old ORed miter). Pairs in node order, in
batches of `batch` (`ZS_SEQCORR_BATCH`, default 64), one ORed miter per batch,
each query on the cones of its batch only (fresh solver, local numbering).
Per-query limit `pair_s` (`ZS_SEQCORR_PAIR_S`, default 10 s, dv-solve only):
a batch over the limit splits in two, a single pair is dropped. Base case
merges proved pairs into later cones (fraig-style); induction does not merge,
and adds hypotheses CEGAR-style (only those its model's frame 0 breaks).
`ZS_SEQCORR_LOG=1` prints stage times to stderr.

| design | solver | batch | seqcorr (s) | result |
|---|---|---|---|---|
| rpc4 | old single | - | 4.3 | 3999 -> 3461 |
| rpc4 | dv-solve | 1 | 238 (5835 calls, ~40 ms Python build each) | 3999 -> 3461 |
| rpc4 | dv-solve | 64 | 13.0 (114 calls) | 3999 -> 3461 |
| rpc4 | dv-solve | 512 | 8.1 (19 calls) | 3999 -> 3461 |
| rpc0 (480 s budget) | dv-solve | 256 / 64 | 478, stopped (batches hit the 10 s limit) | none |
| rpc0 (480 s budget) | dv-solve | 1 | 478, stopped: base 229 s (1504 calls, 0 limits), induction unfinished | none |
| rpc0 | pysat | 1 | 106.6 (base 47 s); whole optimize 114.7 s | 10264 -> 9876 |
| rpc0 | pysat | 64 | hung (> 590 s; no limit for pysat) | - |

rpc0 has 1504 candidates from simulation, every one survives the base case.
dv-solve's cost per call is a Python rebuild of the problem (~47k clauses on
rpc0) plus a fresh, non-incremental solve; pysat on the same queries is ~5x faster.

## A6b.2: rpc0 optimizer under 2 minutes (pysat)

seqcorr `correspond` gains two knobs. `pair_conf` (`ZS_SEQCORR_PAIR_CONF`,
default 20000): pysat's per-query limit, in conflicts (`conf_budget` +
`solve_limited`; CaDiCaL 1.5.3 ignores `interrupt()`, so a time limit is not
possible). `query_s` (`ZS_SEQCORR_QUERY_S`, default 0.03 on pysat, 0 =
fixed batch on dv-solve): the batch size adapts so that a query takes about
this long (halved when a query takes over 2x, doubled up to `batch` when
under 0.5x; a limit halves it too). Proved merges are unchanged everywhere.

| design | solver | batch | seqcorr (s) | result |
|---|---|---|---|---|
| rpc0, profiled | pysat | 64 fixed | 127 (base 71 s, 11 limits) | 10264 -> 9876 |
| rpc0, profiled | pysat | 16 / 8 / 4 / 2 fixed | 110 / 97 / 62 / 77 | 10264 -> 9876 |
| rpc0, profiled | pysat | adaptive, 0.1 s | 72 (base 22, induction 41) | 10264 -> 9876 |
| rpc0, dfm EmitSV | pysat | adaptive, 0.1 s | 106 (emit task) | 10264 -> 9876 |
| rpc0, dfm EmitSV | pysat | adaptive, 0.03 s | emit task 55 s and 77 s (two runs) | 10264 -> 9876 |
| rpc0, profiled | dv-solve | 64 fixed, pair_s 2 | 394 (base 141, induction 253); whole 411 s | 10264 -> 9876 |
| rpc4, profiled | pysat | 4 fixed / 64 fixed / adaptive | 21.0 / 5.4 / 5.2 | 3999 -> 3461 |
| rpc4, dfm EmitSV | pysat | adaptive, 0.03 s | 3.1 (emit task 3.9 s) | 3999 -> 3461 |
| rpc4, profiled | dv-solve | 4 fixed / 64 fixed / adaptive 0.1 | 100 / 12.3 / 83 | 3999 -> 3461 |

The batch adapts to wall time: under the profiler queries look ~2x slower,
so 0.1 s there behaves like 0.03 s without it. dv-solve has a fixed rebuild
cost per call (~40 ms on rpc4), so smaller batches only add calls: it keeps
the fixed batch. With dv-solve rpc0 now finishes (411 s) but not in 120 s.

Checks: `rtl-eq-opt` 3/3 pass, `rtl-eq-spl-rpc0-opt` passes (both with
`ZS_SAT_SOLVER=pysat`; rtl-emit-rpc0-opt budget raised 60 -> 180 s); zuspec-synth
10 test_proc_* files 114 passed on both backends.

syn-algo with the optimizer on pysat (`ZS_SAT_SOLVER=pysat dfm run -f -j 4 syn-algo`;
rpc4-opt and rpc0-opt added to the corpus; LUT4/FF/CCU2C, Fmax MHz median of seeds):

| step | rpc1 | rpc1-opt | rpc4 | rpc0 | lowering s | L/U/E | note |
|---|---|---|---|---|---|---|---|
| A6b.2 | 1222/136/103.7/137.4 | 761/131/118.2/155.5 | 2343/135/48.2/60.7 | 10428/68/164.6/194.4 | rpc1 0.4, rpc1-opt 1.2, rpc4 0.7, rpc0 1.1 | - | pysat seqcorr; rpc1 see below |

| design | LUT4 | FF | CCU2C | Fmax s6 | Fmax s8 | cpb | lowering s |
|---|---|---|---|---|---|---|---|
| rpc4 | 2343 | 135 | 12 | 48.2 | 60.7 | 5 | 0.7 |
| rpc4-opt | 2525 | 127 | 0 | 44.7 | 60.0 | 5 | 3.8 |
| rpc0 | 10428 | 68 | 0 | 164.6 | 194.4 | 2 | 1.1 |
| rpc0-opt | 9542 | 66 | 0 | 293.7 | 346.7 | 2 | 58.4 |

- rpc0-opt: -886 LUT4 (-8.5%), yosys synth 2037 s against 3714 s for rpc0.
  The rpc0 Fmax figures (16 rounds in one cycle at 165-350 MHz) look too high
  to trust; the timed path was not checked.
- rpc4-opt has fewer AIG nodes and FFs but 182 more LUT4 than rpc4 (no carry
  chains: the optimizer's bit-blasted output loses yosys's arithmetic mapping).
- rpc1 (no optimizer) is 1222 LUT4, not P0's 845: its emitted SV is byte-identical
  to the rpc1-no1a (Q3 fix 1a off) view. Fix 1a no longer takes effect by default;
  not investigated here (follow-up).


## X1.3a: does XLS accept the DES blocks? (survey)

`XlsEngine().accepts(...)` (zuspec-be-xls) on the elaborated IR that EmitSV reads
(`rundir/org.fwip.des.{q1-top-elab,rtl-elab-rpc1}`); scripts in `rundir/x13/`.

| Block | Shape in fe-sv IR | Verdict as is | After a trial adapter (`rundir/x13/adapt.py`) |
|---|---|---|---|
| rpc1 `fw_des` | `ProcBlock` TASK `run` (prologue + forever), ports as API endpoints `req: fw_get_if<des_req_t>`, `rsp: fw_put_if<des_rsp_t>`, helper functions in `proc_funcs` | rejected: "component 'fw_des' has no run()" | rejected: "type DataTypeStruct is not in the static subset" (both channel types are packed structs) |
| q1-round `des_q1_round` | `ProcBlock` STEP `step` (`lower` false), plain wire ports (`FieldInOut` ints), no run() | not tried as is (no run()) | not adapted yet: needs wires as level channels |

Gaps between fe-sv's IR and be-xls's input shape (GetIF/PutIF port fields + a `run`
Function, ints/enums/arrays only):
1. Ports are API endpoints (`fw_get_if`/`fw_put_if`, element type a `DataTypeRef`), not port fields.
2. `run()` is a `ProcBlock` (TASK, or STEP for a per-cycle block), not a `Function`;
   helpers are in `proc_funcs`, not `functions`.
3. A get is `await req.get(r)` (SV output argument), not `r = await req.get()`; ports are
   referenced as `ExprHierarchical`, not by field.
4. Packed structs (`des_req_t`, `des_rsp_t`, `r.key`) are not in XLS's static subset.
5. A STEP block's wire ports must become XLS level (`single_value`) channels.

No oracle rows yet: they need gaps 1-5 closed in zuspec-be-xls (X1.3b-d), then the splice
in EmitSV (X1.3e).

## X1.3b/c: fe-sv's run() through XLS (rpc1)

zuspec-be-xls `from_fesv.py` (`normalize`, called from engine `_lower` when a component has
task/step blocks and no `run` Function) closes gaps 1-4 inside be-xls, plus three found on the way:
- SV expression sizing: be-xls wants equal operand widths; `_Sizer` / `size_component` inserts
  SV's casts (unsized literal = 32-bit signed, context-determined ops, assignment truncation).
- Lookup tables (`PC1_T` ... `SBOX_T`, SV localparam arrays in `proc_consts`) become array
  literals of sized elements; descending ranges reversed; ranges not starting at 0 rejected.
- `if (n != 0 && (i+1) % n == 0) tick(this);` is dropped whole once `tick` is (XLS schedules);
  otherwise its `% n` failed be-xls's divide-by-zero rule (D-1).

| Block | Verdict | Build (opt_main + codegen_main, 1 stage) | Function |
|---|---|---|---|
| rpc1 `fw_des` | accepted | `fw_des.sv`: `req[120:0]` (decrypt,key56,data), `rsp[63:0]`, `_vld/_rdy`, clk, rst | be-xls interpreter: key 133457799BBCDFF1, 0123456789ABCDEF -> 85E813540F0AB405 and back (`rundir/x13/interp_check.py`) |
| q1-round `des_q1_round` | accepted (X1.3d) | `des_q1_round.sv`: in `load`, `decrypt`, `din[63:0]`, `kin[55:0]`; out `lr[63:0]`; clk, rst; no vld/rdy (level channels) | X1.3e.1: same as the SV cycle for cycle (19999 random cycles, `rundir/x13/q1eq/tb.sv`); X1.3e.2: `dfm run q1-xls` PASS (652 blocks) with it spliced in |

X1.3d: `normalize` turns a STEP block's wires (`FieldInOut`) into level ports (pragma
`fw_flow: level` -> single_value channel): an input is got once at the top of each activation
into a local `<name>__in`; an output keeps its value in state `<name>__q` and is put once at the
end. Inout wires, written inputs, and wires on a TASK block are rejected.

X1.3e.1: the output is now put at the *top* of each activation (the pin shows the register, as
the SV always_ff does), and the engine's build passes `lower_proc.codegen_flags`, which adds
`--flop_single_value_channels=false` when the block has wires (pragma `fw_wire`). Built q1-round:
no input flops, `assign lr = __lr__q`. Lockstep with the emitted `des_q1_round` under Verilator:
19999 cycles, 0 mismatches (a mutated bench, `decrypt` inverted, gives 19005).

X1.3e.2: EmitSV `block_engines` ("comp=engine;..." in dfm; dict in `emit_sv`): the engine builds
the component before flattening into `<out>/<mod>_xls/<mod>_xls.sv`; the generated `<mod>.sv`
becomes its header plus `<mod>_xls u_<mod>_xls (.*, .rst(1'b0));` (reset tied off when the
emitted module has none). `tests/q1/flow.yaml` view `q1-xls` (`block_engines: des_q1_round=xls`):
`dfm run -f q1-xls` -> `[tb] 652 blocks, 0 errors`, PASS; `dfm run -f q1` still PASS.

X1.3e.3: rpc1's `fw_des` (the run() block) built by XLS and spliced the same way. For engine
`xls`, fe-sv passes `data_suffix=_data`, `valid_suffix=_valid`, `ready_suffix=_ready`
(`emit.py` `_BLOCK_ENGINE_OPTS`) so the built ports are `req_data/req_valid/req_ready`, ... and
`.*` connects them; the packed `des_req_t`/`des_rsp_t` ports connect to XLS's bit vectors
under Verilator. Views `rtl-emit-rpc1-xls` / `rtl-rpc1-xls` (src/rtl/flow.yaml) and bench
`rtl-eq-ao-rpc1-xls` (tests/eq/flow.yaml; against the reference model, random gaps and
backpressure, transaction for transaction): `[tb] 2652 compared, 1304 known answers, 0 errors`,
PASS. A mutated XLS module (`rsp_data ^ 1`) fails (3304 errors). The cycle-locked bench (spl
lockstep) is not used: XLS's block is another micro-architecture. Its last response is at cycle
4886 against 46273 for our rpc1 (opt or not): with one pipeline stage XLS unrolls the 16 rounds
into one activation, i.e. a whole DES per cycle (an rpc16-like shape), so the size comparison in
X1.3e.4 must set it against the matching local shape, rpc0 (DES_RPC=0, whole DES per cycle:
last response at cycle 6691 on the same bench; XLS 4886, i.e. fewer handshake bubbles).

### X1.3e.4: XLS-built against our own blocks (ECP5)

`dfm run -j 4 syn-xls` (syn/flow.yaml: `syn-xls-rpc1-*`, `syn-xls-q1-round-*`; log
rundir/x13/syn-xls.log). rpc0 and rpc1 rows are the cached corpus numbers above (rpc0's yosys
takes ~1 h; not re-run). Fmax: nextpnr, median of 3 seeds, MHz; "path ns" is the longest path
nextpnr reports when it is not register to register (it times no pin-to-register path).

| design | engine | LUT4 | FF | CCU2C | Fmax s6 | Fmax s8 | longest path s6 / s8 ns | cycles a block | bench last rsp |
|---|---|---|---|---|---|---|---|---|---|
| q1-round | local | 554 | 125 | 1 | 118.7 | 152.2 | (reg-reg) | 17 | q1 PASS |
| q1-round-xls | XLS | 731 | 125 | 3 | 130.5 | 165.5 | (reg-reg) | 17 | q1-xls PASS |
| rpc1 | local | 845 | 136 | 3 | 111.3 | 144.6 | (reg-reg) | 17 | 46273 |
| rpc0 | local | 10428 | 68 | 0 | (164.6) | (194.4) | pin-reg 107-113 / 83-89 | 2 | 6691 |
| rpc0-opt | local + optimizer | 9542 | 66 | 0 | (293.7) | (346.7) | not extracted | 2 | - |
| rpc1-xls | XLS, 1 stage | 9340 | 0 | 0 | none | none | pin-pin 107-110 / 84-86 | 1 | 4886 |
| rpc1-xls-flop | XLS, channels flopped | 9974 | 187 | 0 | 13.6 | 17.4 | (reg-reg 73-76 / 55-58) | 1 (guess) | not run |

- rpc0's Fmax in parentheses is a control path: its 16-round datapath starts at the pins, so
  the real cycle is the pin-to-register path, ~110 ns at s6 (~9 MHz). The same holds, less
  sharply, for every local shape whose round reads the request pins in its accept cycle (Q3's
  inreg note, [results-q3.md](results-q3.md)).
- rpc1-xls has no flip-flop at all: be-xls declares the req/rsp channels `flop_kind=none` and
  the proc's state is optimized away, so request to response is one combinational path; nextpnr
  finds no clocked path. Its 16 rounds are the same depth as rpc0's (~17 ns of logic at s6,
  the rest routing).
- rpc1-xls-flop is a measurement only (rundir/x13/rpc1-xls-flop/: `flop_kind=flop` sed into
  the opt IR, codegen with the same flags, sv2v, yosys and 6 nextpnr runs by hand). With both
  channels registered nextpnr times the whole DES: 13.2-13.6 MHz (s6), 17.0-17.9 MHz (s8).
  Not bench-checked; its cycles a block is a guess from XLS's one-stage pipeline.
- Size: XLS's whole-DES block is 9340 LUT4 against our 10428 (rpc0, -10%) and 9542 (rpc0 with
  the optimizer, -2%). For one round a cycle, ours is smaller: 554 against 731 LUT4 (XLS +32%),
  at 10% lower Fmax (118.7 vs 130.5 MHz s6).
- Cycles: XLS's handshake takes a request every cycle (bench: 4886 against rpc0's 6691 on the
  same traffic); rpc0 takes one every 2.
- So as an oracle: on the round, local scheduling is smaller and XLS's mapping is faster; on the
  unrolled DES, XLS is up to 10% smaller and loses no depth. Neither engine pipelines the
  16 rounds; that is phase C's job (C1), with XLS's `pipeline_stages` as a reference shape.

Scripts: `rundir/x13/xls_run.py <elab dir> <comp>` (normalize, accepts, build into
`rundir/x13/build-<comp>/`), `interp_check.py`. be-xls unit tests: `tests/unit/test_from_fesv.py`.

## Z1d: optimizer passes on the optimization IR

A restructuring with no change in output, so the result is a golden record rather than QoR.

- **Golden record** (Z1d.1): `syn/opt_golden.py --seeds 200 --check` lowers and optimizes 400
  random processes (A0b's generator, 200 seeds x DES facts off/on) and hashes the emitted
  Verilog, the optimizer report and the FSM/port/fact tables of each; it also hashes the 45
  `rtl-emit-*` SV files of the corpus (after `dfm run -f -j 4 rtl-eq`). Baseline
  `rundir/z1d_golden.json`. With `ZSP_PASS_LIMIT=2` all 400 cases differ, so it sees changes.
- **Moves** (Z1d.2, Z1d.3): the passes are in zuspec-synth `opt/passes.py`; one entry point
  `opt.pipeline.optimize(nl, opts)` takes its options as an argument or from `Netlist.lopts`
  (the `_OPT` global is gone). After each: SV, report and tables identical on all 400 fuzz
  cases and 45 corpus files; `rtl-eq` passes.
- **Tables kept valid** (Z1d.4): after every pass, FSM state registers and endpoint vars are
  remapped to the signal that replaced them, else dropped; stale facts are dropped; under
  `verify_passes` a stale entry is an error. SV, reports and corpus unchanged; only the table
  hashes changed (170 of 400 fuzz cases, e.g. a queue endpoint's data var now names the
  register that replaced it). Golden re-recorded; the old one is
  `rundir/z1d_golden_pre_z1d4.json`.

## A3: narrowing

Passes `narrow`, `narrow_regs`, `narrow_tables` (zuspec-synth `opt/narrow.py`, in the BASIC
fixpoint; on by default with the optimizer). `$ZSP_NARROW=0` turns them off for a run.

- **Golden 1b** (fix 1b off, optimizer on, view `rtl-emit-rpc1-no1b-opt`): its fw_des.sv is
  byte-identical to rpc1's (all fixes on): no subtractor ahead of `SHIFT_T`, and
  `run_i + 1 == 15` became `run_i == 14`. Lockstep `rtl-eq-spl-rpc1-no1b-opt` passes.
- **Q** (rpc1/2/4/8 by `dfm run -f syn-algo-<d>-pnr`, each with and without `ZSP_NARROW=0`;
  logs rundir/a36/). The optimizer is on in both columns. LUT4 / FF / Fmax s6 / s8:

| design | narrowing off | narrowing on (default) | LUT4 |
|---|---|---|---|
| rpc1 (= rpc1-no1b-opt) | 761 / 131 / 118.2 / 155.5 | 893 / 131 / 110.5 / 139.9 | +17% |
| rpc2 | 1257 / 129 / 74.1 / 98.6 | 1407 / 129 / 74.2 / 96.1 | +12% |
| rpc4 | 2525 / 127 / 44.7 / 60.0 | 2443 / 127 / 45.5 / 58.1 | -3% |
| rpc8 | 5349 / 125 / 22.9 / 29.7 | 4378 / 125 / 22.7 / 31.0 | -18% |

- Against q3-rpc1 ([results-q3.md](results-q3.md), 845 / 136 / 111.3 / 144.6) rpc1 with fix 1b
  off and narrowing on is +5.7% LUT4, -5 FF, -0.7% / -3.3% Fmax. By §2.2's rule (more than 5% on
  rpc1 *and* the same direction on q1-iter or rpc4) that is noise: rpc4 moves the other way.
  The A3 gate ("within noise of q3-rpc1") is met.
- The rpc1 +17% against the optimizer without narrowing is outside the ±10% band seen in Q3,
  from a five-line change in the round counter's control (`run_i + 1` on 4 bits, `run_i_sh1`
  rewritten on `run_i` bits, `run_i == 14`). The logic is smaller in the SV; the LUT4 count
  is ABC9's mapping of the rest. Not chased here: A2 (word-level) and B2 (timing report) are
  where to see whether the data path's mapping moved.
- rpc1's Fmax at speed 8 is -10% with narrowing (155.5 to 139.9); speed 6 -6.5%.
- FF counts are the same with and without narrowing: no DES register narrowed beyond what
  `seq_const` already did (A3.2).
- rpc8 lowering is now ~48 s (optimizer on by default since A6c), not 1 s.
- Not checked: golden 3b's narrowing part (fix 3b off with the optimizer: the fix-off views
  run with the optimizer off), and B2's path report (B2 not built).

## A5a: next-value merging and hold where unread

Passes `hold_unread` (once, before BASIC) and `merge_arms` (in BASIC), zuspec-synth `opt/arms.py`;
on by default with the optimizer. `ZSP_HOLD_UNREAD=0 ZSP_MERGE_ARMS=0` turns both off.

- **Golden 3c** (fix 3c off, optimizer on, view `rtl-emit-rpc1-no3c-opt`, bench
  `rtl-eq-spl-rpc1-no3c-opt` in `rtl-eq-opt`, passes): `run_cd`'s next value has the same arms
  as with fix 3c on (load `req_data` / round step / shift 1 / shift 2 / hold; 6387 vs 6385
  chars); fix 3c off without the optimizer has extra hold/AND arms (7062 chars). Area
  (`dfm run -f syn-algo-rpc1-no3c-opt-pnr`, new task in syn/flow.yaml), LUT4 / FF / Fmax s6 / s8:
  rpc1 (all fixes, A5a on) 811 / 131 / 117.3 / 149.0; rpc1-no3c (optimizer off) 1031 / 136 /
  111.3 / 135.7; **rpc1-no3c-opt 752 / 131 / 108.5 / 142.0**: 7% fewer LUT4 than with the hand
  fix, Fmax -7.5% / -4.7% (within the ±10% seed band). Golden 3c met: the pass replaces fix 3c.
- **Counts** (rundir/a5a5_count.py): rpc1 156 arms merged, 5 registers held; rpc4 846 merged, 4 held.
- **Q** (rpc1/2/4/8 by `dfm run -f syn-algo-<d>-pnr`, with and without the two env vars; logs
  rundir/a5a5_{on,off}_<d>.log, tables rundir/a5a5_{on,off,on2}_table.txt). Optimizer on in
  both columns. LUT4 / FF / Fmax s6 / s8, and netlist nodes after the optimizer
  (opt-passes.jsonl, off logs in rundir/a5a5_off_passes/):

| design | A5a off | A5a on (default) | LUT4 | nodes off -> on |
|---|---|---|---|---|
| rpc1 | 893 / 131 / 110.5 / 139.9 | 811 / 131 / 117.3 / 149.0 | -9.2% | 1407 -> 1530 (+9%) |
| rpc2 | 1407 / 129 / 74.2 / 96.1 | 1448 / 129 / 77.2 / 96.8 | +2.9% | 2084 -> 2248 (+8%) |
| rpc4 | 2443 / 127 / 45.5 / 58.1 | 2765 / 127 / 43.7 / 59.1 | +13.2% | 3455 -> 4020 (+16%) |
| rpc8 | 4378 / 125 / 22.7 / 31.0 | 4381 / 125 / 24.4 / 31.3 | +0.1% | 5616 -> 5892 (+5%) |

- No FF change: `hold_unread` adds enables, it removes no register.
- `merge_arms` grows the netlist on every design: one run of it (rpc1 7th pass 1466 -> 1709
  nodes; rpc4 last pass 3458 -> 4020) rebuilds each merged arm's condition as an OR of path
  conjunctions, not shared with the tree, and later passes do not win it back. `hold_unread`
  adds 5-9 nodes. rpc4's +13% LUT4 follows the node growth; rpc1's -9% LUT4 / +7% Fmax goes
  against it (ABC9 maps the load-or-step `cd` and the round counter better).
- By §2.2's rule (more than 5% on rpc1 and the same direction on q1-iter or rpc4) neither move
  is clean: rpc1 and rpc4 disagree. Next: build each merged condition from the tree itself
  (the tree with leaves replaced by 1/0, sharing its nodes) and keep a merge only if it does
  not add nodes (outline A5a.6).

### A5a.6: merge conditions and a size guard

Three ways to write a merged arm's condition were measured (LUT4, ECP5 pnr; nodes after
the optimizer from opt-passes.jsonl). `_leaves` = OR of path conjunctions (A5a.5); `_cond` =
the tree with leaves set to 1/0 (shares the tree's nodes); guard = keep a register's merge only
if it adds no nodes to the whole netlist (`dag_size`, not counting nodes the rest builds).

| configuration | rpc1 | rpc2 | rpc4 | rpc8 | rpc1-no3c-opt |
|---|---|---|---|---|---|
| A5a off | 893 | 1407 | 2443 | 4378 | - |
| `_leaves`, no guard (A5a.5) | 811 | 1448 | 2765 | 4381 | 752 |
| `_cond` + guard | 852 | 1407 | 2670 | 4355 | 935 |
| `_cond`, no guard | 811 | 1638 | 2703 | 4710 | 806 |
| **hybrid (kept)**: `_leaves` unguarded before seqcorr, `_cond` + guard after | **811** | 1448 | 2670 | **4355** | **752** |

- Hybrid nodes: rpc1 1530, rpc2 2248, rpc4 3458, rpc8 5613 (off 1407/2084/3455/5616): the early
  unguarded merges still add nodes on rpc1/rpc2, but the run after seqcorr (rpc4 3458 -> 4020
  in A5a.5) no longer grows anything.
- Kept: it has the best rpc1, rpc8 and DES `cd` (fix 3c off: 752, 7% under the hand fix), and
  is the best on rpc4 of the merging forms. Still worse than A5a off on rpc2 (+2.9%) and rpc4
  (+9.3%): node and bit counts do not predict LUTs (rpc4's few guarded merges, run_lr 64b and
  run_i 5b, shrink `dag_size` yet add LUTs). A LUT-aware cost is left as a follow-up.
- Switches: `opt/arms.py` `HYBRID` (False: one form everywhere), `GUARD` (False: never guard);
  the seqcorr pass sets `ctx.state['after_seqcorr']`.

## A5b: invariants from port protocols

Pass `protocol_fold` (zuspec-synth `opt/protocol.py`), in the default pipeline after seqcorr;
`ZSP_PROTOCOL=0` turns it off. It proposes protocol facts from the port and FSM tables, proves
them by induction (Houdini, pysat, seqcorr's AIG), and folds muxes whose select is fixed under
them, only in terms that read a register the fold leaves otherwise unread.

- **Golden 2, queue part** (fix 2 off, optimizer on, view `rtl-emit-rpc1-no2-opt`, bench
  `rtl-eq-spl-rpc1-no2-opt` in `rtl-eq-opt`, passes): proved `run_req_w -> run__state in {1}`,
  `run_rsp_qv -> run__state in {3}`, `!(run_req_w & run_rsp_qv)` in 0.3 s; the 121-bit get queue
  `run_req_qd` is gone. Area (`dfm run -f syn-algo-rpc1-no2-opt-pnr`, new task in syn/flow.yaml),
  LUT4 / FF / cells / Fmax s6 / s8:

| design | LUT4 | FF | cells | Fmax s6 / s8 |
|---|---|---|---|---|
| rpc1-opt (all hand fixes) | 811 | 131 | 1237 | 117.3 / 149.0 |
| rpc1-no2 (fix 2 off, optimizer off) | 1266 | 322 | 2247 | 95.7 / 124.3 |
| rpc1-no2-opt, `ZSP_PROTOCOL=0` | 1388 | 315 | 2500 | 100.2 / 125.0 |
| **rpc1-no2-opt (A5b on)** | **1047** | **195** | **1614** | **115.9 / 149.9** |

- A5b removes 120 FF and 341 LUT4 against the optimizer without it. Against the hand fix, +64 FF
  is the put item register `run_rsp_qd` (A5c's provenance part); +236 LUT4 also left for A5c.
- First version folded everywhere: no register removed on rpc1/2/4/8 but SV grew (rpc2 81 -> 116
  KB), since path-sensitive folding copies shared terms per path. The pass now dry-runs and folds
  only readers of registers that become unread; rpc1/2/4/8 SV is byte-identical to A5b off.

## A5c: state provenance, state narrowing, dead state

Pass `provenance` (zuspec-synth `opt/state.py`), in the default pipeline after `protocol_fold`;
`ZSP_PROVENANCE=0` turns it off. It proves `qv -> qd == E` for a put register `qd` loaded as
`ite(L, E, qd)` (with the A5b invariants) and makes the put's data wire read `E`; `coi` then
drops `qd`. A5c.1 also made the equivalence check compare a put's data only while its valid is high.

- **Golden 2, put part** (fix 2 off, optimizer on, `rtl-emit-rpc1-no2-opt`): the 64-bit put
  register `run_rsp_qd` is gone; FF 131 (gate: <= 136). Met.
- **Golden 3b, register part** (fix 3b off, optimizer on, new view `rtl-emit-rpc1-no3b-opt`,
  bench `rtl-eq-spl-rpc1-no3b-opt` in `rtl-eq-opt`): no 1-bit index flops; the tests are logic on
  `run_i[3:0]` each cycle. Met by "the path is no longer": Fmax is above the hand fix. No pass built.
- **Dead and zero-width state:** `coi` and `drop_const_regs` already remove every register with
  no live bit; none survives on rpc0..rpc8. Registers with some live bits keep their declared
  width, their constant bits written 0 (`run_r <= {x, 120'd0}`, `run_i <= {1'd0, ...}`); yosys
  drops those flops, so the FF counts below already exclude them. No pass built.

Area (`dfm run -f syn-algo-<d>-pnr`), LUT4 / FF / Fmax s6 / s8 MHz:

| design | LUT4 | FF | Fmax s6 / s8 |
|---|---|---|---|
| rpc1-opt (all hand fixes) | 811 | 131 | 117.3 / 149.0 |
| rpc1-no2 (fix 2 off, optimizer off) | 1266 | 322 | 95.7 / 124.3 |
| rpc1-no2-opt, A5b only (before A5c) | 1047 | 195 | 115.9 / 149.9 |
| **rpc1-no2-opt (A5b + A5c)** | **952** | **131** | **114.6 / 146.4** |
| rpc1-no3b (fix 3b off, optimizer off) | 661 | 132 | 108.7 / 142.2 |
| **rpc1-no3b-opt** | **1176** | **129** | **127.8 / 169.3** |
| rpc1-no3b-opt, `ZSP_MERGE_ARMS=0` | 1054 | 129 | 128.3 / 165.3 |
| rpc1-no3b-opt, A3/A5a/A5b/A5c passes all off | 1052 | 129 | 126.2 / - |

- rpc1-no2-opt, +141 LUT4 vs the hand fix: `E` is a copy of the last round's logic, which also
  feeds the state, on the output path.
- rpc1-no3b-opt, +515 LUT4 vs optimizer off: `merge_arms` makes `run_cd`'s next value a 5-arm
  priority chain over raw `run_cd` bits (load / step / shift 2 / shift 1 / hold), so the shift
  muxes the round function already computes are built a second time (122 LUT4). The other ~390
  LUT4 come from the base optimizer (seqcorr/obsmerge/fixpoint), with every newer pass off.
  Not fixed here; left to A2 (select merging/lifting with sharing).

## A2: word-level simplification

### A2.2: area-only LUT4 (LUT4a)

The default `synth_lattice` LUT4 is depth-driven (abc9 wide-LUT mapping: PFUMX/L6MUX) and
noisy: on rpc1-no3b-opt, an edit that only changes dead bits (coi: `run_r[119:0]` next = 0)
moved it 661 -> 790 with the same gate netlist into LUT mapping, and seqcorr, which shrinks
the gate netlist (1104 -> 1049 cells), moved it to 1052. So the default LUT4 cannot judge a
pass's area. `syn/qor_table.py` now prints a LUT4a column: yosys's LUT4 for the same sv2v.v
under `synth_lattice -nowidelut` (the flow's own synth.ys, area-only), cached in each synth
rundir's `stat_area.json` (keyed by the sv2v.v md5). `python syn/qor_table.py --fixoff --area`
fills missing entries (14 s for the 16 rows below, 8 at a time). rpc0/rpc0-opt are not
measured: -nowidelut on rpc0 did not finish in 9 min.

| design | LUT4 (pnr, default map) | LUT4a | FF | Fmax s6 / s8 |
|---|---|---|---|---|
| rpc1 (= rpc1-opt SV) | 811 | 795 | 131 | 117.3 / 149.0 |
| rpc2 | 1448 | 1366 | 129 | 77.2 / 96.8 |
| rpc4 | 2670 | 2216 | 127 | 42.5 / 57.6 |
| rpc4-opt | 2443 | 2191 | 127 | 45.5 / 58.1 |
| rpc8 | 4355 | 3577 | 125 | 24.4 / 32.5 |
| q1-iter | 864 | 622 | 125 | 110.3 / 144.0 |
| rpc1-no1a | 1222 | 690 | 136 | 103.7 / 137.4 |
| rpc1-no1b | 799 | 683 | 136 | 104.1 / 142.6 |
| rpc1-no2 | 1266 | 973 | 322 | 95.7 / 124.3 |
| rpc1-no2-opt | 952 | 1145 | 131 | 114.6 / 146.4 |
| rpc1-no3a | 654 | 720 | 136 | 110.6 / 143.4 |
| rpc1-no3b | 661 | 693 | 132 | 108.7 / 142.2 |
| rpc1-no3b-opt | 1176 | 797 | 129 | 127.8 / 169.3 |
| rpc1-no3c | 1031 | 788 | 136 | 111.3 / 135.7 |
| rpc1-no3c-opt | 752 | 837 | 131 | 108.5 / 142.0 |

- Under area mapping the optimizer's fix-off views read differently: fix 3b off +104 LUT4a
  (not +515), fix 2 off **+172** (default LUT4 said -314: the 64-FF put register is gone but
  logic grows), fix 3c off +49 (default said -279). A2.3-A2.5 judge on LUT4a.
- rpc1-no3b-opt with A2.1's pass limits (rundir/a21): opt off 693, +seqcorr 657, full 797;
  the 140 above seqcorr is mostly merge_arms (A2.3 target).
- Fix-off rows without the optimizer are often *smaller* in LUT4a than rpc1 (683-720 vs 795):
  the Q3 hand fixes buy Fmax/depth under the default mapping, not area.

### A2.3: merge_arms keeps shared selects whole

On rpc1-no3b-opt, merge_arms (before seqcorr, unguarded) flattened `run_cd`'s next value: 312
of its 336 inner `ite` nodes were also read by other logic (the round function's shift muxes),
so the merged chain rebuilt them (dag_size outside the shared nodes 152 -> 414 bits). Now an
inner `ite` reachable from another root (outputs/wires, or another register's next value) is a
leaf of the merge, and a tree that is itself shared is not merged (`opt/arms.py`
`_shared_ites`, flag `SHARE`, `$ZSP_MERGE_SHARE=0` = old behavior). Script:
rundir/a23/cd.py. SV changed for rpc1 (= rpc1-opt), rpc2, rpc1-no1b/2/3b/3c-opt; rpc0, rpc4,
rpc8 SV unchanged.

| design | LUT4a before | LUT4a after | LUT4 (default) after | Fmax s6 / s8 after |
|---|---|---|---|---|
| rpc1 | 795 | **675** | 852 (was 811) | 111.4 / 144.8 |
| rpc2 | 1366 | **1239** | 1407 (was 1448) | 75.6 / 96.3 |
| rpc4 | 2216 | 2216 | 2670 | 42.5 / 57.6 |
| rpc8 | 3577 | 3577 | 4355 | 24.4 / 32.5 |
| rpc1-no3b-opt | 797 | **662** (no-opt 693) | 770 (was 1176) | 115.2 / 147.8 |
| rpc1-no2-opt | 1145 | **1027** (no-opt 973) | 1397 (was 952) | 105.8 / 142.0 |
| rpc1-no3c-opt | 837 | **687** (no-opt 788) | 778 (was 752) | 106.2 / 144.2 |

- The optimizer now saves area on fix 3b off (-31 vs no-opt) and 3c off (-101); fix 2 off is
  still +54 (A2.4/A2.5 target). rpc1 is now *smaller* than all fix-off no-opt rows (683-720).
- Default-map LUT4 moves both ways (rpc1 +41, rpc1-no2-opt +445): wide-LUT mapping noise.
  Fmax rpc1 117.3 -> 111.4 at s6 (default map). Not re-synthesized: rpc1-opt, rpc1-no1b-opt
  (same/updated SV; their syn rows are stale).

### A2.4: simplification group (all rules on)

zuspec-synth `opt/simplify.py`, pass `simplify` in the BASIC fixpoint before `merge_arms`.
Rules `ite_chain`, `ite_lift`, `eq_fold`, `ult_const`, `sel_bits` (docs/optimizer.rst);
`$ZSP_SIMPLIFY=0` off, `$ZSP_SIMPLIFY_RULES=a,b` picks rules. SV changed for every corpus
design; rtl-eq 18/18, rtl-eq-opt 7/7; golden re-made (old rundir/z1d_golden.pre-a24.json).

| design | LUT4a A2.3 | LUT4a A2.4 | LUT4 (default) | Fmax s6 / s8 |
|---|---|---|---|---|
| rpc1 | 675 | **665** | 702 | 115.9 / 144.7 |
| rpc2 | 1239 | 1238 | 1149 | 75.1 / 97.3 |
| rpc4 | 2216 | **2204** | 2759 | 44.3 / 59.1 |
| rpc8 | 3577 | 3645 (+68) | 4931 | 23.8 / 30.3 |
| rpc1-no3b-opt | 662 | 662 | 770 | 115.2 / 147.8 |
| rpc1-no2-opt | 1027 | 1027 (no-opt 973) | 1397 | 105.8 / 142.0 |
| rpc1-no3c-opt | 687 | 740 (+53) | 781 | 105.8 / 137.8 |

- Mixed with all rules on: wins on rpc1/rpc4, losses on rpc8 and fix-3c-off. A2.5 measures
  each rule alone (`ZSP_SIMPLIFY_RULES=<rule>`) and keeps the ones that win.

### A2.5: each simplify rule alone; default keeps `ite_chain`

Each rule run alone (`ZSP_SIMPLIFY_RULES=<rule>`, `dfm run -f syn-algo-<d>-pnr`, LUT4a);
baseline = simplify off (A2.3). Script: `rundir/a25_run.sh <rule|off|all|default>`.

| design | off (A2.3) | ite_chain | ite_lift | eq_fold | ult_const | sel_bits | ite_chain+eq_fold | all (A2.4) |
|---|---|---|---|---|---|---|---|---|
| rpc1 | 675 | 675 | 675 | 659 | 675 | 676 | 659 | 665 |
| rpc2 | 1239 | 1239 | 1239 | 1246 | 1239 | 1258 | 1246 | 1238 |
| rpc4 | 2216 | 2216 | 2216 | 2222 | 2216 | 2231 | 2222 | 2204 |
| rpc8 | 3577 | 3577 | 3577 | 3577 | 3577 | 3645 | 3577 | 3645 |
| rpc1-no2-opt | 1027 | 1007 | 1027 | 1027 | 1027 | 1016 | 1024 | 1027 |
| rpc1-no3b-opt | 662 | 662 | 662 | 664 | 662 | 671 | 664 | 662 |
| rpc1-no3c-opt | 687 | 692 | 687 | 687 | 687 | 740 | 692 | 740 |
| **total** | 10083 | **10068** | 10083 | 10082 | 10083 | 10237 | 10084 | 10181 |

- Kept by default: `ite_chain` only (`DEFAULT` in opt/simplify.py): -15 total, worst +5.
  `ite_lift` and `ult_const` never change the DES netlist; `eq_fold` is -1 total (rpc1 -16,
  rpc2/rpc4 +6..7), within LUT4a noise, and makes ite_chain+eq_fold worse than ite_chain
  alone; `sel_bits` costs 154 (rpc8 +68, 3c-opt +53): the and-mask form maps worse than a mux.
- All rules stay available (`ZSP_SIMPLIFY_RULES=all`). Default rerun matches the ite_chain
  column; rtl-eq, rtl-eq-opt pass; golden re-made (old rundir/z1d_golden.pre-a25.json).
- A2 overall (A2.1 start -> now, LUT4a): rpc1 795 -> 675, 3b-opt 797 -> 662, 2-opt 1145 -> 1007,
  3c-opt 837 -> 692; almost all from A2.3 (merge_arms sharing), not the rewrite rules.

## A4: specialization on FSM state; bounded BDD

Passes `specialize` (`opt/specialize.py`, Shannon expansion on registers of <= 3 bits,
kept only if the DAG shrinks; `ZSP_SPECIALIZE=1`) and `bdd` (`opt/bdd.py`, bounded ROBDD,
16 leaves / 2000 nodes per term, applied only if the DAG shrinks; `ZSP_BDD=1`), both run
once after `hold_unread`. Script: `rundir/a43_run.sh <label> [VAR=val..]` (synth+pnr, LUT4a).

| design | default (A2.5) | SPECIALIZE=1 | SPECIALIZE=1 BDD=1 |
|---|---|---|---|
| rpc1 | 675 | 675 | 675 |
| rpc2 | 1239 | 1239 | 1239 |
| rpc4 | 2216 | 2216 | 2187 |
| rpc8 | 3577 | 3577 | 3656 |
| rpc1-no2-opt | 1007 | 1007 | 1007 |
| rpc1-no3b-opt | 662 | 662 | 662 |
| rpc1-no3c-opt | 692 | 692 | 692 |
| **total** | 10068 | 10068 | 10118 |

- `specialize` leaves the SV unchanged on all seven: after Q3 and A5a the FSM state
  register (`run__state`, 2 bits) has only two or three reads left. The plan's estimate
  (-50 to -150 LUT4 on rpc1) assumed state-dependent terms that Q3 already removed.
- `bdd` fires (rpc1: -12 DAG nodes) but later passes reach the same SV on five designs;
  rpc4 -29, rpc8 +79 (net +50). Node counts do not predict LUTs here either.
- Provenance finding: without the DAG guard, `bdd` grew rpc1-no2-opt's DAG by 2 nodes and
  `provenance` then no longer proved the put register a copy (FF 131 -> 195, LUT4a +73).
  The guard (apply only if the DAG shrinks) fixed it; provenance is sensitive to the
  form of `E`, not only its function.
- Decision: both stay off by default. rtl-eq and rtl-eq-opt pass with both on; with
  defaults opt_golden shows 0 differing. Not run: fw-picorv32 cross-check (not a gate).

## B1: ECP5 delay model back-tested against nextpnr

`python syn/b1_backtest.py [--model ecp5-s8 --speed 8]` (via `direnv exec`; ~2 min).
Model: `proc/timing.py` `analyze` with `DelayModel.load("ecp5-s6")` on the run netlist
(`capture_netlists`); worst register endpoint (netlist outputs feed the wrapper's `rsp`
registers, so they get wire + setup too). nextpnr: median over seeds 1-3 of the
reg-to-reg critical path in rundir/org.fwip.des.syn-algo-<view>-pnr. Netlist inputs come
straight from pins, which nextpnr does not time, so pin paths are dropped on both sides.

Designs: the plan named q1-iter, q2-rpc1, q3-rpc1, ref-ao, rpc4. Substituted the syn-algo
corpus views that have both an elab IR and pnr runs (rpc1 = q3-rpc1 shape; rpc1-no3c-opt
stands in for a fix-off view). ref-ao is hand RTL with no zuspec netlist: skipped.
rpc0/rpc0-opt: nextpnr's reg-to-reg path is the 3.4 ns handshake (datapath is pin-fed): skipped.

Change made: `timing.py` `MERGE_MAX` (cone support at which a 1-bit cone is cut at its
operands; was `CONE_MAX` = 128) is now 16 (= lut_k^2, about two LUT levels of abc
restructuring). The model's per-hop wire (727 ps) matched nextpnr's mean routing hop
(~750 ps on rpc2); the error was logic depth: a 106-120 input cone costed as an ideal
4-ary LUT tree (2-4 levels) where nextpnr's path has 12 LUT levels.

| view | model s6 ns | nextpnr s6 ns (min-max) | err % | model s8 ns | nextpnr s8 ns | err % |
|---|---:|---:|---:|---:|---:|---:|
| rpc1 | 9.92 | 8.97 (8.85-9.04) | +10.5 | 7.57 | 6.91 | +9.6 |
| rpc1-opt | 8.96 | 8.52 (8.39-8.55) | +5.1 | 6.83 | 6.71 | +1.8 |
| rpc1-no3c-opt | 9.19 | 9.13 (9.12-9.35) | +0.7 | 7.01 | 7.52 | -6.8 |
| rpc2 | 14.73 | 13.24 (13.14-14.42) | +11.3 | 11.24 | 10.39 | +8.2 |
| rpc4 | 23.40 | 23.54 (22.64-23.68) | -0.6 | 17.86 | 17.37 | +2.8 |
| rpc4-opt | 19.55 | 21.97 (21.39-23.59) | -11.0 | 14.92 | 17.21 | -13.3 |
| rpc8 | 39.12 | 41.06 (39.97-41.09) | -4.7 | 29.80 | 30.74 | -3.1 |
| mean / max abs | | | +1.6 / 11.3 | | | -0.1 / 13.3 |

Target ±15% at speed 6: met (also at speed 8). Other cuts tried at speed 6 (max |err|):
MERGE_MAX 128 (old) 68.0 (all fast, rpc4-opt -68); 32: 37.6 (fast); 8: 32.0 (slow);
4: 42.7 (slow). With the old cut, `lut_k=2` gave 54.9 and `wire=1000` gave 59.3 (rpc4-opt
stays far off: a wire constant cannot fix a missing depth). Fanout routing factor not
needed. The model's worst endpoint is always `run_lr` (the round datapath); nextpnr's
named path starts at `run_req_w` (load handshake) and ends in `rsp` bits through the
same round logic; path-level agreement is B2's check.

## B2: timing report worst path vs nextpnr endpoints (B2.3)

`python syn/b2_endpoints.py` (ecp5-s6, speed 6; pins dropped as in B1; ~1 min). Model worst vs nextpnr reg-to-reg critical path per seed. nextpnr flops named after a top pin (`rsp_TRELLIS_FF_Q_n`) are mapped to the register that drives the pin (the top only renames pins; the emitted SV has `rsp_data = {run_lr[56], ...}`), so `rsp` is register run_lr:

| view | model worst (ns) | model end <- start | seed | nextpnr (ns) | nextpnr end <- start | end rank | end+start rank |
|---|---|---|---|---|---|---|---|
| rpc1 | 9.92 | reg run_lr <- run_rsp_qv | 1 | 8.97 | reg run_lr <- run_req_w | 1 | - |
| rpc1 | 9.92 | reg run_lr <- run_rsp_qv | 2 | 9.04 | reg run_lr <- run_req_w | 1 | - |
| rpc1 | 9.92 | reg run_lr <- run_rsp_qv | 3 | 8.85 | reg run_lr <- run_req_w | 1 | - |
| rpc2 | 14.73 | reg run_lr <- run_rsp_qv | 1 | 13.24 | reg run_lr <- run_req_w | 1 | - |
| rpc2 | 14.73 | reg run_lr <- run_rsp_qv | 2 | 13.14 | reg run_lr <- run_req_w | 1 | - |
| rpc2 | 14.73 | reg run_lr <- run_rsp_qv | 3 | 14.42 | reg run_lr <- run_req_w | 1 | - |
| rpc4 | 23.40 | reg run_lr <- run_rsp_qv | 1 | 23.54 | reg run_lr <- run_req_w | 1 | - |
| rpc4 | 23.40 | reg run_lr <- run_rsp_qv | 2 | 22.64 | reg run_lr <- run_req_w | 1 | - |
| rpc4 | 23.40 | reg run_lr <- run_rsp_qv | 3 | 23.68 | reg run_lr <- run_req_w | 1 | - |
| rpc8 | 39.12 | reg run_lr <- run_i | 1 | 41.06 | reg run_lr <- run_req_w | 1 | - |
| rpc8 | 39.12 | reg run_lr <- run_i | 2 | 41.09 | reg run_lr <- run_req_w | 1 | - |
| rpc8 | 39.12 | reg run_lr <- run_i | 3 | 39.97 | reg run_lr <- run_req_w | 1 | - |

Finding: the worst endpoint matches on all four designs: nextpnr's slowest path ends at run_lr (the result register that drives `rsp`), and run_lr is the model's rank-1 endpoint. Delays agree within ~11% (model +11% rpc1, +8% rpc2, ~0% rpc4, -3% rpc8). The start differs: nextpnr starts at run_req_w (through the `req_valid` pin's LUT, cells yosys names `req_valid_LUT4_*`), the model at run_rsp_qv (rpc8: run_i). Both are one-bit control registers that select run_lr's next value; the model keeps only the slowest start per endpoint (`Endpoint.start`), so a near-tie start is not listed; how close run_req_w's arrival at run_lr is in the model was not measured. Earlier reading of this table (a wrapper register outside u_des) was wrong: the wrapper is a rename only.

## B4a: induction variables retimed (fixes 1a, 3a as a pass)

zuspec-synth stage `retime_iv` (`proc/retime_iv.py`; EmitSV `run_retime_iv`, off by default). `fw_des.sv` md5 with the optimizer off, rundir/b4a/:

| design | fixes on | 1a off + retime_iv | 3a off + retime_iv | moves (3a off) | moves (fixes on) |
|---|---|---|---|---|---|
| rpc1 | 99ac2e3f | same | same | 5 | 0 |
| rpc2 | e783f8d3 | same | same | 5 | 0 |
| rpc4 | 1f4aed2e | same | same | 5 | 0 |
| rpc8 | e362b3a5 | same | same | 5 | 0 |

The 5 moves are `run_i := 0` and the four constant starts of its 3b shadows (`run_i_sh0..3`), ahead of the wait for the request. With the optimizer on, view rpc1-no3a-iv (`dfm run -f syn-algo-rpc1-no3a-iv-pnr`) emits the same SV as rpc1 (md5 46e32b5c): 852 LUT4 / 131 FF / 111.4 / 144.8 MHz, as rpc1; lockstep bench rtl-eq-spl-rpc1-no3a-iv (in `rtl-eq-fixoff`) passes. Golden 3a met, so the B2 worst path is rpc1's (run_lr <- run_rsp_qv, not the index adder).

Finding: fix 1a is a no-op on every DES shape (1a off gives the fixes-on SV with or without the pass). DES's round loop (`if (n != 0 && i != 15 && (i+1) % n == 0) tick`) is lowered by from_core `_Task._segmented`, which places the step itself, before the 1a code in `_for` runs. Golden 1a is met trivially. Fix 3b is not retired by B4a (its sub-item was dropped: golden met with 3b on).

## G1: Q3 point fixes 1a, 1b, 3a, 3c retired (off by default)

Owner decision 2026-11-30: retire 1a 1b 3a 3c (off by default, flag kept), keep 2 and 3b,
retime_iv on by default. zuspec-synth `from_core.Q3_FIXES_DEFAULT = {2, 3b}` is
`RunLowerOptions.q3_fix`'s default, `RunLowerOptions.retime_iv` True; EmitSV `run_retime_iv`
true and new `run_q3_fix_on` (turns retired fixes back on; `run_q3_fix_off` wins). The P0
fix-off views in src/rtl/flow.yaml set `run_q3_fix_on: "1a,1b,3a,3c"` (+ `run_retime_iv: false`
except rpc1-no3a-iv), so their SV is unchanged.

Gates: rtl-eq, rtl-eq-opt, rtl-eq-fixoff pass. opt_golden: 400 fuzz cases same; corpus SV of
the default views changed (rpc0, rpc1, rpc1-opt, rpc2, rpc4, rpc4-opt, rpc8), fix-off views
same; golden re-recorded (old: rundir/z1d_golden.pre-g1.json).

rpc1, same run (LUT4 / FF / Fmax s6 / s8, median of 3 seeds): old default (all six fixes,
= rpc1-no3a-iv SV) 852 / 131 / 111.4 / 144.8; new default **675 / 131 / 109.5 / 133.0**
(-21% LUT4, Fmax -2% s6 / -8% s8). New defaults: rpc2 1347 / 129 / 71.4 / 94.3, rpc4 3116 / 127 /
41.9 / 54.1, rpc8 6354 / 125 / 22.6 / 29.8 (no same-run old-default rows for these).

## B3.1: the greedy delay engine on rpc0 (baseline for sdc)

`delay` engine (zuspec-synth proc/sched/delay.py), model ecp5-s6, optimizer off, rpc0 elab.
Probes: rundir/b3/probe_delay.py, untimed_probe.py (logs rundir/b3/*.log).

- As shipped it does nothing on DES: from_core marks every run() process `timed=True`
  (program order is cycle order), and `place()` skips timed processes. rpc0 at 9 ns:
  0 edges, measured worst path 82.9 ns.
- With the process forced untimed (probe only), periods at the hand shapes' Fmax:

| period ns | walk's edges (cycles) | measured worst ns | after budget loop (rounds=3) | SV lines |
|---|---|---|---|---|
| 9.0 (rpc1) | 9 (10) | 10.3 > 9 | 15 edges (16 cycles = rpc1), 6.3 ns | 1062 |
| 13.5 (rpc2) | 7 (8 = rpc2) | 11.3 | - | 2290 |
| 22.0 (rpc4) | 3 (4 = rpc4) | 21.9 | - | 4066 |

- The engine finds the hand round counts. At 9 ns its estimate (about 2 rounds in 8.3 ns)
  is optimistic: two rounds lowered measure 10.3 ns, so the loop falls back to one round per cycle.
- Each schedule is the unrolled loop cut into states: every round has its own logic,
  not one round's logic reused under a counter as in the hand rpc-k (rpc1 SV 860 lines). Area
  should be near rpc0's (about 10k LUT4) plus state, not rpc1's 675 (guess: not synthesized;
  rpc0 yosys takes about 1 h). Correctness not checked (no lockstep: probe only).
- For B3: (1) a run() region needs a way to be untimed before any engine can place its cycles;
  (2) sdc must keep the loop rolled (an II/latency per iteration), or reuse needs D2 binding,
  or it only matches the hand shapes in Fmax, not in area.

## B3.2: the sdc constraint graph on rpc0 (feasibility, earliest schedule)

zuspec-synth `proc/sched/sdc.py`: regions (runs of assignments in untimed code),
difference constraints (causality, delay over the budget from `timing._Arrival`, ports
pinned to the first cycle, region end, backedges with `ii`, optional latency),
Bellman-Ford feasibility and the earliest (ASAP) solution. No clock edges are placed yet
(B3.4). Probe: `direnv exec . python rundir/b3/sdc_probe.py 9.0 13.5 22.0` (ecp5-s6,
run() forced untimed; log rundir/b3/sdc_probe.log).

| period (ns) | unrolled: ops / constraints | cycles (ASAP) | ops per cycle | hand shape |
|---|---|---|---|---|
| 9.0 | 55 / 903 | 16 | 25, then 2 each | rpc1 (16) |
| 13.5 | 55 / 868 | 8 | 27, then 4 each | rpc2 (8) |
| 22.0 | 55 / 805 | 4 | 31, then 8 each | rpc4 (4) |

The first cycle holds the ops that chain nothing (unchecked guess: the 16 `run_i := k`
constant writes and the ops around the loop) and the first round(s); each later cycle holds
1, 2 or 4 rounds (2 ops a round: cd, lr). Same counts as the hand rpc-k and as
B3.1's greedy engine. Each run is ~0.9 s. With the round loop kept rolled (the design as
given), the round loop is a kept loop, placed as one unit, so the graph sees only the
2- and 5-op regions around it and adds no cycles: scheduling a rolled loop needs B3.3/B3.4
to choose rounds per iteration (open question to the owner).

## B3.3: register bits and period search in the sdc scheduler

zuspec-synth `proc/sched/sdc.py`: `min_regs(r, latency=None)` gives the schedule with the
fewest register bits (per op: width x cycles from its write to its last read in the region)
at the fewest cycles or a given latency, by min-cost flow on the LP's dual
(`networkx.network_simplex`; schedule = residual-graph potentials). `min_budget(r, latency)`
bisects over the chains' arrivals (stored once by `build`; `rebudget` re-derives the delay
constraints without recomputing them) for the least budget that fits a latency.
Unit tests check optimality by brute force on a 6-op region. Probe:
`direnv exec . python rundir/b3/sdc_obj_probe.py 9.0 13.5 22.0` (ecp5-s6, rpc0 run() unrolled,
forced untimed; log rundir/b3/sdc_obj_probe.log). Build 0.9 s once; each solve or search < 0.01 s.

| period (ns) | cycles | bits ASAP | bits min_regs |
|---|---|---|---|
| 9.0 | 16 | 3494 | 3494 |
| 13.5 | 8 | 1687 | 1687 |
| 22.0 | 4 | 723 | 723 |

| cycles | least period (model, ns) | hand shape (pnr Fmax period) |
|---|---|---|
| 16 | 5.10 | rpc1 (9.0) |
| 8 | 9.92 | rpc2 (13.5) |
| 4 | 20.51 | rpc4 (22.0) |
| 2 | 38.05 | |
| 1 | 81.99 | |

On unrolled DES the earliest schedule already has the fewest bits (each round's values are
read in the next op: nothing to move). The model's least periods are below the hand
designs' measured periods at 16 and 4 cycles; they are delay-model estimates of the
datapath only (no control, no pnr), not Fmax.

## B3.3b: a kept loop unrolled by k, k chosen from the period

zuspec-synth `proc/unroll.py` `unroll_by(d, k, pred, made)`: a kept loop of `trip`
iterations becomes one of `trip/k` whose body is k copies; copies are unguarded where the
full unroll would fold every guard to true (a counted loop), else copy j > 0 is under the
loop's guard (refused with a `continue`). `proc/sched/sdc.py` `kept_loops(d)`,
`pick_unroll(d, pi, loop, model, budget, ks, latency=0, ii=None)`: the largest k whose
k-copy body, as a region, fits `latency + 1` cycles; `tried[k]` = least budget for it.
Tests: `tests/test_proc_unroll.py` (partial: same netlist after full unroll; bounded
equivalence with a break), `tests/test_proc_sched_sdc.py` (pick vs least budgets).
Probe: `direnv exec . python rundir/b3/unroll_probe.py 9.0 13.5 22.0` (ecp5-s6, rpc0
run() rolled; log rundir/b3/unroll_probe.log; ~14 s per pick, mostly k=16's arrivals).

| period (ns) | k picked | fits one cycle |
|---|---|---|
| 9.0 | 1 | no |
| 13.5 | 1 | no |
| 22.0 | 2 | yes |

| k (rounds per pass) | least period, rolled (model, ns) | ii 1, latency 1 | unrolled, same cycles (B3.3) |
|---|---|---|---|
| 1 | 14.65 | 10.73 | 5.10 |
| 2 | 19.47 | 19.47 | 9.92 |
| 4 | 29.10 | 29.10 | 20.51 |
| 8 | 46.64 | 46.64 | 38.05 |
| 16 | 90.57 | 90.57 | 81.99 |

Expected k = 1/2/4 at the rpc1/2/4 periods; got 1 (not fitting)/1 (not fitting)/2. The
rolled body is ~9 ns slower than the unrolled one at k = 1: its key schedule `run_cd :=` is
10.73 ns alone (the round `run_lr :=` 4.14 ns), because the round index `run_i` is no longer
a constant: the first-round load mux (`run_i == 0`) and the round-dependent shift stay in
the body, and the round reads cd after them (cd..lr 14.65 ns). Overlapping passes
(ii 1, latency 1: cd one cycle ahead of lr) gives 10.73 ns at k = 1 and nothing at k >= 2
(cd feeds cd within a pass). Closing the gap needs the index logic out of the round's
path: cd precomputed a round ahead (C1 pipelining / B4 retiming) or specialised on the
index (A4, fix 3b's narrow index registers); B3.5 measures what the rolled shape costs.

## B3.5: DES with no hand ticks, scheduled by the sdc engine

rpc0 (run() with no hand-placed ticks) lowered with `run_engine:
"sdc:period=<p>,keep=1,untimed=1,model=ecp5-s6"` (src/rtl/flow.yaml `rtl-emit-rpc0-sdc9/13/22`).
`untimed=1` lets the engine place edges in run(), a timed process; writes to vars the outside
sees every cycle (ports, nets driven by `assign`, e.g. the request-ready flag) keep program
order (sdc.py `_seen`). Benches: `dfm run -f -j 4 rtl-eq-sdc` (6 PASS, 2652 blocks, 0 errors).
Synth + pnr: `dfm run -f syn-algo-rpc0-sdc<p>-pnr` (syn/flow.yaml; ~20 s each, run in
parallel); `python syn/qor_table.py`. Median of 3 seeds; cpb = cycles per block at full rate
(bench: 45085 / 90169 / 26521 cycles for 2652 blocks). Throughput = Fmax s6 / cpb.

| design | shape the engine chose | LUT4 | FF | Fmax s6 / s8 (MHz) | target (MHz) | cpb | Mblocks/s (s6) |
|---|---|---|---|---|---|---|---|
| rpc0-sdc9 | loop refused (run_cd alone 10.0 ns > budget), fully unrolled, 16 cycles | 1427 | 128 | 118.1 / 153.2 | 111 | 17 | 6.95 |
| rpc1 (hand, rolled) | 1 round per cycle | 675 | 131 | 109.5 / 133.0 | | 17 | 6.44 |
| rpc1-opt | | 811 | 131 | 117.3 / 149.0 | | 17 | 6.90 |
| rpc0-sdc13 | rolled, k = 1, 2 cycles per pass | 700 | 130 | 140.1 / 182.2 | 74 | 34 | 4.12 |
| rpc0-sdc22 | rolled, k = 2, 8 passes of 1 cycle | 1491 | 129 | 71.4 / 92.9 | 45 | 10 | 7.14 |
| rpc2 (hand) | 2 rounds per cycle | 1347 | 129 | 71.4 / 94.3 | | 9 | 7.93 |
| rpc4 (hand) | 4 rounds per cycle | 3116 | 127 | 41.9 / 54.1 | | 5 | 8.38 |

- Every sdc view meets its period on silicon (speed 6): 9 ns by 6%, 13.5 and 22 ns by far.
- At 9 ns the engine matches the hand rpc1 cycle count and Fmax but at twice the area: the
  rolled k=1 body does not fit 9 ns in the model (its key schedule `run_cd :=` is 10.7 ns
  alone, see B3.3b), so the loop is fully unrolled into 16 cycles of distinct logic.
- At 13.5 ns k = 1 needs 2 cycles per pass for the same reason (10.7 ns + the round > 13.5
  less margin): rpc1's area, but half its throughput, and 140 MHz says the model is ~2x
  pessimistic for this body (nextpnr's real cycle is ~7.1 ns).
- At 22 ns k = 2 lands next to the hand rpc2: +11% LUT4, the same Fmax, one cycle more per
  block (the pass loop's exit/entry cycle).
- What would close the gaps: the index-dependent key-schedule path out of the round (C1
  pipelining or B4 retiming, or A4 specialising on the index), and a delay model fitted on
  rolled bodies (B1 was fitted on unrolled ones). The engine's lowering time is not in
  qor_table's lowering column (only syn-algo runs' dfm traces are read).

## C1: DES run() pipelined at one block a cycle

Views (src/rtl/flow.yaml): run() lowered as written, round loop `fw_ii=1`, inner
loop unrolled; stages cut either by `fw_latency=4` only (`rtl-emit-rpc0-pl`) or by
the ecp5-s6 delay model at 9 ns (`rtl-emit-rpc0-pl9`, 15 stage registers).
Benches `dfm run -f -j 4 rtl-eq-pl`: both views give the reference's answers under
random gaps, and with no gaps take one block a cycle (2652 blocks: last response
cycle 2658 at latency 4, 2669 at latency 16; 0 stalls). Synth+pnr:
`dfm run -f syn-algo-rpc0-pl9-pnr` (~35 s). References from syn/results-q0.md.

| design | LUT4 | FF | LUT4+FF | RAM | Fmax s6 / s8 (MHz) | cpb |
|---|---|---|---|---|---|---|
| rpc0-pl9 | 4889 | 2010 | 6899 | 0 | 116.0 / 146.8 | 1 |
| ref-po (perf_opt wrapped, FIFO in LUT RAM) | 3702 | 2029 | 5731 | 32 DPR16X4 | 128.6 / 175.2 | 1 |
| ref-po-ff (FIFO in flip-flops) | 5366 | 4077 | 9443 | 0 | 143.1 / 187.3 | 1 |

ppa-plan §2 pipelined target (LUT4+FF <= 1.1x, Fmax >= 0.9x):
- vs ref-po: area 1.20x (miss; ref-po also has 32 LUT-RAM cells the count misses),
  Fmax s6 0.90x (on the line), s8 0.84x (miss).
- vs ref-po-ff (the fair FIFO-free comparison, results-q0 "pipelined, FIFO-free fw"):
  area 0.73x (pass), Fmax s6 0.81x, s8 0.78x (miss).
- FF: the SV declares 3698 register bits (3509 in stages: per stage 64 `lr`, 56 `cd`,
  and the whole 121-bit request `run_r` in 14 stages); yosys drops the unread `run_r`
  bits, leaving 2010, the same as perf_opt's 2029. C3 (register minimization) should
  carry only the live request bits in the SV itself.
- Critical path (s6, seed 1, 9.2 ns, 76% routing): `run__state` -> the get handshake
  (`req_valid` LUT) -> stage 0's select between the get buffer `run_pl_q_req_data` and
  the pins -> IP + first round -> `run_pl1_run_pl_w_run_lr`. Pin-to-register `<async>`
  14.0-18.5 ns: stage 0 starts at the pins through the same select, untimed by nextpnr.
  The delay model does not count the handshake and buffer-select in stage 0; C2 (stall
  and controller generation) owns that path (register the input, or give stage 0 margin).
- rpc0-pl (latency 4) puts all 16 rounds in stage 1 and stages 2-4 only delay the
  result (as-written schedule with no period: `fw_latency` alone does not balance the
  stages). Its yosys run did not finish in 590 s (rpc0's single-cycle cone takes ~1 h);
  not synthesized. Use rpc0-pl9 as the pipelined QoR row.

## C2: stall and controller generation on DES rpc0-pl9

Stall policy per loop attribute (zuspec-synth docs/pipelining.rst "Stall policies");
rpc0-pl9 (II 1, 15 stages cut at 9 ns by ecp5-s6). Every view passes `dfm run -f -j 4
rtl-eq-pl` (results and `+rate_check=4`): 2652 blocks at one a cycle, no stalls; latency
17 with skids. Synth+pnr: `dfm run -f syn-algo-rpc0-pl9[-<policy>]-pnr`.

| view | fw_in, fw_out, fw_stall | LUT4 | FF | Fmax s6 / s8 (MHz) |
|---|---|---|---|---|
| rpc0-pl9 | bypass, queue, global | 4889 | 2010 | 116.0 / 146.8 |
| rpc0-pl9-inskid | skid, queue, global | 4771 | 2132 | 110.2 / 146.4 |
| rpc0-pl9-skid | skid, skid, global (= `fw_policy=auto`) | 4817 | 2197 | 142.0 / 172.2 |
| rpc0-pl9-skid-valid | skid, skid, valid | 5764 | 2197 | 97.1 / 117.9 |
| rpc0-pl9-skid-s4-9 | skid, skid, skid:4/9 | 5165 | 2441 | 130.7 / 170.8 |

- Goal (s6 >= 129 MHz, ref-po's Fmax) met by skid/skid/global: 142.0 MHz, 1.10x ref-po
  and 0.99x ref-po-ff; LUT4+FF 7014, 1.22x ref-po, 0.74x ref-po-ff.
- Input skid alone: ready is a flop, but the put's ready still drives the global enable
  to every stage, so the critical path moves there (110 MHz). With the output skid the
  enable is a register too.
- Per-stage stalls (`valid`) ripple the enable from the last stage to stage 0 (97 MHz,
  +947 LUT4); skid boundaries at stages 4 and 9 cut it (131 MHz) for a second register
  set per cut (+244 FF). At full rate bubbles never form, so these only cost.
- `fw_policy=auto` (C2.6) resolves to skid/skid/global where the loop's shape allows
  (falls back per side otherwise); on rpc0-pl9 its SV is byte-identical to rpc0-pl9-skid.
  Per-stage stalls are never chosen: their benefit (collapsing bubbles under gappy
  input) is not visible to the delay model.

## C3: register minimization and cross-stage rewrites on DES rpc0-pl9-skid

rpc0-pl9-skid (skid/skid/global, 15 stages cut at 9 ns). Every step passes `dfm run -f -j 4
rtl-eq` and `rtl-eq-pl`. Synth+pnr: `dfm run -f syn-algo-rpc0-pl9-skid-pnr`.

| step | SV flop bits | LUT4 | FF | Fmax s6 / s8 (MHz) |
|---|---|---|---|---|
| C2 (before C3) | 3698 | 4817 | 2197 | 142.0 / 172.2 |
| C3.1 live-bit registers | 2197 | 4842 | 2197 | 138.1 / 182.0 |
| C3.3 rotations folded | 2206 | 3848 | 2206 | 144.7 / 200.3 |

- C3.1: zuspec-synth run_lower `project()` declares each register field with only its live
  bits (bits whose next is not const == init); the 121-bit request `run_plK_run_r` is now
  1 bit per stage. Yosys already trimmed those bits, so FF/LUT4 are unchanged (Fmax noise);
  the SV is readable and smaller (stage flops 3509 -> 1821).
- C3.2: no equal registers to combine. seqcorr already runs after pipelining; a re-run on the
  optimized netlist (`rundir/c32_probe.py`) merges 0 of 2197 live flops: each stage holds a
  different in-flight block, and the skid copies differ by design. Dropped.
- C3.3: zuspec-synth proc/permfold.py `fold_permutations` rewrites chains of constant
  permutations (DES key rotations, with the encrypt/decrypt select) onto a snapshot of their
  source, so every stage carries the PC1 output and selects its subkey bits from it instead of
  re-rotating and registering the key (one 2:1 mux per bit per stage removed). -994 LUT4
  (-21%), +9 FF, Fmax +5% / +10%. `ZSP_PERMFOLD=0` turns it off.
- vs C1's rpc0-pl9: LUT4+FF 6054 vs 6899 (0.88x), Fmax 1.25x / 1.36x.
- vs references: LUT4+FF 1.06x ref-po (5731, which also has 32 LUT-RAM cells), 0.64x ref-po-ff
  (9443); Fmax s6 1.13x ref-po (128.6), 1.01x ref-po-ff (143.1).

## B4b.4: the unbalanced DES pipeline retimed (Leiserson-Saxe) vs the balanced cut

rpc0-pl is run() pipelined at II 1 with `fw_latency=4` and no delay model: all 16
rounds land before stage 1, stages 2..4 are empty (analyze worst 87.8 ns). rpc0-pl-rt is
the same view with EmitSV `run_retime: true`: zuspec-synth stage `retime` (after the
optimizer) moves the pipeliner's stage data registers to the minimum period under
ecp5-s6 (`proc.retime.min_period`), then to the fewest register bits there (`min_area`),
and rebuilds the netlist (`apply`). rpc0-pl22 is the balanced reference: the pipeliner
cuts the stages itself by the ecp5-s6 model at 22 ns (4 stages). yosys + nextpnr, 6 seeds.

| design | LUT4 | FF | Fmax s6 | Fmax s8 | lowering s |
|---|---|---|---|---|---|
| rpc0-pl22 (balanced, cut by the pipeliner) | 5711 | 555 | 43.1 | 54.9 | - |
| rpc0-pl-rt (unbalanced, retimed) | 6603 | 2107 | 56.5 | 72.3 | 79.7 |

- Retiming reaches and passes the balanced cut: +31% Fmax (s6), for 3.8x the flip-flops
  and +16% LUT4. analyze: 21.48 ns retimed vs 25.33 ns balanced (the pipeliner cuts
  at statement granularity; retiming cuts inside the sbox mux trees, so 1857 of the
  1914 moved bits are 1-bit ite nodes).
- rpc0-pl (unretimed) is not synthesized: yosys runs > 590 s on it.
- Benches: `dfm run -f -j 4 rtl-eq-pl` includes rtl-eq-ao-rpc0-pl-rt (results vs
  area_opt) and -rate (+rate_check=4, one block a cycle): both pass.

## D1.1: shape estimates without place-and-route (DES)

`syn/d1_estimate.py --budget 60` lowers each view in-process (optimizer on, 60 s
budget) and runs zuspec-synth `proc/shape.py` `estimate` (ecp5-s6, pin paths left
out as nextpnr reports). pnr columns from `syn/qor_table.py` (s6); rpc0 pnr is the
-opt row's LUT4. Estimate time: lowering (1.5-66 s) plus < 1 s.

| view | LUT4 est / pnr | FF est / pnr | MHz est / pnr |
|---|---|---|---|
| rpc0 | 6502 / 9542 (0.68x) | 66 / 66 | 292.7 / 293.7 |
| rpc1 | 765 / 811 (0.94x) | 131 / 131 | 137.6 / 117.3 |
| rpc2 | 1196 / 1347 (0.89x) | 129 / 129 | 98.5 / 71.4 |
| rpc4 | 2136 / 2443 (0.87x) | 127 / 127 | 50.5 / 45.5 |
| rpc8 | 3820 / 6354 (0.60x) | 126 / 125 | 24.9 / 22.6 |
| rpc0-pl9 | 5809 / 4889 (1.19x) | 2019 / 2010 | 111.7 / 116.0 |
| rpc0-pl9-skid | 5768 / 3848 (1.50x) | 2206 / 2206 | 142.2 / 144.7 |
| rpc0-pl22 | 6157 / 5711 (1.08x) | 555 / 555 | 42.7 / 43.1 |
| rpc0-pl-rt | 6853 / 6603 (1.04x) | 2107 / 2107 | 46.6 / 56.5 |

- FF: exact (within 9 bits) on every view.
- MHz: within 20% except rpc2 (+38%); order matches pnr except two near-ties
  (rpc1 vs pl9, rpc4 vs pl-rt).
- LUT4: 0.6-1.5x; order right within the rpc family and within the pipelines;
  rpc8 and pl9-skid are the outliers (rpc8 under: wide S-box tables; pl9-skid over:
  small xor/mux trees behind slice/concat that abc packs into neighbours).
- Fixes in this item: a register's hold mux `ite(en, d, self)` costs no LUT (the
  flop's CE; pl9-skid 7326 -> 5768); timing `_cone1` counts never-arriving inputs
  toward the MERGE_MAX cut, so pin paths left out cannot make a 1-bit cone slower
  (rpc1 108.8 -> 137.6 MHz). Emitted SV unchanged (opt_golden 0 differ).
- Open: registered-input MHz can still exceed pins-left-out MHz on rpc4/rpc8
  (53.1 vs 50.5, 25.5 vs 24.9): other cone kinds (LUT packing, ite trees) still
  cut on live inputs only.

## D1.2: shape search, the curve and a pick for a goal (DES)

`python syn/d1_search.py --budget 60 --period 9.5 --rate 0.3` (zuspec-synth
proc/shape_search.py `search`; each d1_estimate view is one shape, ~3.5 min all).
`*` = Pareto (no shape has <= LUT4, <= period and >= rate, better in one);
`>` = pick: least LUT4 meeting the goal. Pin paths left out (as nextpnr).

| | shape | LUT4 | FF | period ns | rate (blocks/cycle) |
|---|---|---|---|---|---|
| * | rpc1 | 765 | 131 | 7.27 | 0.059 |
| * | rpc2 | 1196 | 129 | 10.16 | 0.111 |
| * | rpc4 | 2136 | 127 | 19.79 | 0.200 |
| * | rpc8 | 3820 | 126 | 40.22 | 0.333 |
| >* | rpc0-pl9-skid | 5768 | 2206 | 7.03 | 1.000 |
| | rpc0-pl9 | 5809 | 2019 | 8.96 | 1.000 |
| | rpc0-pl22 | 6157 | 555 | 23.40 | 1.000 |
| * | rpc0 | 6502 | 66 | 3.42 | 0.500 |
| | rpc0-pl-rt | 6853 | 2107 | 21.48 | 1.000 |

- Goal period <= 9.5 ns, rate >= 0.3 picks rpc0-pl9-skid (142 MHz est, 144.7 pnr):
  the only shape meeting both. rpc8 has the rate but not the clock.
- The space is the fixed list of existing views; enumerating unroll 1..16 x
  pipeline cuts x stall policies from the source is D1.3/D1.4 (Q5 sweep).
- Unit check: zuspec-synth tests/test_shape_search.py (4-round loop: as-written,
  ii 1/2 x latency 1/3, period cuts 10/15/20 ns; the pick is on the curve, meets
  the goal, and a 16 ns goal takes the 15 ns cut, not the 10 ns one).

## D1.3: a goal in flow.yaml picks the shape (DES rpc0)

View rtl-emit-rpc0-goal: EmitSV `run_goal_period_ns: 9.5`, `run_goal_rate: 0.3`, no
shape attrs. The lowering builds each candidate shape from the source, estimates it
(D1.1) and picks the smallest on the curve that meets the goal (D1.2). Report
`fw_des.shapes.txt`:

```
goal: period 9.5 ns, rate 0.3
picked: 0:fw_ii=1,fw_policy=auto;0.0:fw_unroll@7.6ns
>* 0:fw_ii=1,fw_policy=auto;0.0:fw_unroll@7.6ns lut4 5768 ff 2206 period 7.03 ns rate 1.000
 * 0:fw_ii=1,fw_policy=auto;0.0:fw_unroll@9.5ns lut4 5768 ff 2206 period 7.03 ns rate 1.000
 * as-written               lut4 6538 ff   67 period 3.42 ns rate -
  0:fw_ii=1,fw_policy=auto;0.0:fw_unroll@5.7ns failed: no schedule (run_lr chain 5340 ps > 4973)
```

- Picks the fully unrolled skid pipeline (as rtl-emit-rpc0-pl9-skid by hand).
- Benches: `dfm run -f -j 4 rtl-eq-ao-rpc0-goal` (lockstep) and `-goal-rate` pass.
- Goal off: rtl-eq 18/18 pass; opt_golden --check only the new view differed (golden
  re-made; old one rundir/z1d_golden.pre-D1.3.json).
- As-written rate is unknown on DES (wait loops), so as-written never meets a rate goal.
  Explicit loop attrs / rounds per cycle still override the goal.

## D2.1: how much could sharing exclusive operators save? (DES, fw-picorv32)

`rundir/d2_survey.py` (model ecp5-s6 LUT4). An operator is exclusive with another of the
same kind and width when each sits under a different arm of one `ite`: a dominator in
the netlist DAG, with each ite arm its own node. Saving per greedy pair = op area minus a
2:1 mux (1 LUT4/bit) per operand that differs. Logs: rundir/d2_rpc1.log, d2_raw.log,
d2_opt.log, d2_pico.log.

| design | LUT4 model | candidate ops | exclusive pairs | saving LUT4 | % |
|---|---|---|---|---|---|
| rpc1 | 1034 | 8 | 0 | 0 | 0.0 |
| rpc2 | 1647 | 23 | 0 | 0 | 0.0 |
| rpc4 | 2809 | 41 | 0 | 0 | 0.0 |
| rpc8 | 5286 | 77 | 0 | 0 | 0.0 |
| rpc1-opt | 723 | 2 | 0 | 0 | 0.0 |
| rpc8-opt | 3495 | 2 | 0 | 0 | 0.0 |
| pico (as its `lowered` task) | 5061 | 63 | 2 | 10 | 0.2 |
| pico, share_calls/shifts off | 6441 | 79 | 3 | 17 | 0.3 |

- DES has nothing to share: S-boxes lower to ite trees (bitwise "logic", 88% of rpc1),
  all live every cycle; the word ops are counters (add/sub) and state compares (eq).
- On ECP5 LUT4, add/sub/compare never pay: an n-bit add is ~n LUT4 (carry chain) and
  muxing two n-bit operands costs 2n. Only variable shifts (32-bit ~230-490 LUT4), const
  tables and mul >= 32 bits (smaller go to DSPs at 0 LUT4) can pay.
- fw-picorv32 (lowered in-process: its fw-hdl `fw.hdl.fe.elab.flow.lower_design` with
  this tree's zuspec-synth, inputs from its rundir `lowered/lower_inputs.json`, 2.5 s)
  already shares at proc level. LUT4 by its options:

  | share_calls | share_shifts | LUT4 | shifts (lshr+shl+ashr) |
  |---|---|---|---|
  | on | on | 5061 | 503 |
  | on | off | 5459 | 956 |
  | off | on | 5580 | 755 |
  | off | off | 6441 | 1661 |

  So proc-level sharing saves 1380 LUT4 (21%) on picorv32; shift sharing alone 398 (7%).
  What the netlist pass could add on top is 10 LUT4 (0.2%).
- The netlist level cannot see the exclusivity proc level sees: with sharing off the
  netlist-level detector finds 0 of the 7 exclusive shifts. After lowering, each shift's
  result is sliced per bit, and each bit is muxed separately, often by an `and` (a folded
  `ite(c, x, 0)`), so no single ite arm dominates the shift.
- The remaining picorv32 lshr (232 LUT4 in the model) is the load lane shift
  `w >> {off, 3'b000}`. Its amount has only 2 variable bits (a 4-way byte mux), so the
  model over-charges it as a full 32-bit shifter. That's a model issue, not a sharing
  opportunity.
- `proc/shiftshare.py` `share_shifts` is called only by fw-picorv32's front end
  (option `share_shifts`) and zuspec-synth tests; fw-des's run() lowering never calls it.

## E4: optimized DES netlists proved equal to unoptimized ones, unbounded

`python syn/e4_prove.py --design <d> [--sby DIR] [--sby-only] [--mutate] [-v]`
(zuspec-synth `proc/seqequiv.py`: `prove` = signal correspondence on the miter
product machine; `prove_sby` = the same miter checked by SymbiYosys `abc pdr`).
The "before" netlist is the run() lowering with the optimizer off, "after" with it on.

| design | reg bits before -> after | ANDs (miter) | candidates | correspondence | sby abc pdr |
|---|---|---|---|---|---|
| rpc1 | 254 -> 252 | - | 2634 classes | equal, 19.8 s | PASS, 3.6 s |
| rpc1 mutated (rsp_data ^ 1) | 254 -> 252 | - | - | differ at cycle 0 (bounded check), 28 s | FAIL, 0.7 s |
| rpc4 | 253 -> 250 | 19002 | 10245 | equal, 535 s (1 induction iteration, 811 SAT calls) | PASS, 408 s |
| rpc0 | 68 -> 66 | 57321 | 19505 | not finished in 560 s (base case, ~1000 decided) | timeout at 420 s |

- Both methods agree on every design they finish; both catch the mutant.
- rpc4 needed the per-query conflict limit off (`pair_conf=0`, fixed batch):
  with seqcorr's defaults the limit split every batch down to 1 and the first
  induction iteration did not end in 560 s, though every candidate was true.
  `prove` now sets these by default (`$ZS_SEQCORR_PAIR_CONF` / `_QUERY_S` override).
- Register correspondence alone (`--nodes flops`, <1 s) leaves the checks open on
  rpc1 and rpc4: the optimized registers do not map one-to-one onto the originals,
  so internal-signal equalities are needed.
- rpc0 (fully unrolled, wide combinational cones) is out of reach of both in ~7-9 min.
  Logs: rundir/e42_rpc1*.log, rundir/e43_*.log.
