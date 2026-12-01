# fw-des: competitive PPA from `run()`

Plan, 2026-11-29. Goal: from the one process-level `fw_des::run()` (16
rounds as a plain loop), lower shapes that match freecores' hand-written
cores: area_opt (iterative) on area, perf_opt (16-stage pipeline) on
throughput, at comparable Fmax. The package work this needs is done from
this project (§5), following fw-hdl's
`docs/design/run-lowering-plan.md`. The abstraction (layers, decisions,
datapath forms, how each shape is asked for) is
[des-abstraction.md](des-abstraction.md).

## User benefit

A designer writes DES as the algorithm: one `run()`, a `get`, sixteen
rounds, a `put`. They get an iterative core as small as area_opt and a
pipeline as fast as perf_opt from that one source, choosing the shape with
a flow option or a throughput goal rather than rewriting the design. The
pipeline also takes blocks in mixed directions with no drain, which
perf_opt can't. The same steps make `run()` lowering work for every
fw-hdl consumer.

## §0 Status

| Step | What | State |
|---|---|---|
| Q0 | Baseline QoR of the references; side-by-side bench | done: [syn/results-q0.md](syn/results-q0.md); `dfm run eq` passes (4) |
| Q1 | Round datapath QoR through today's `step()` lowering (after run-lowering P1) | done: [syn/results-q1.md](syn/results-q1.md); `dfm run q1` passes |
| Q2 | `run()` lowers as written (packages: run-lowering P0-P5) | done: [syn/results-q2.md](syn/results-q2.md); `dfm run rtl-eq` passes (18), lockstep with rt-sv; QoR not yet competitive (Q3) |
| Q3 | Iterative shape vs area_opt | done: [syn/results-q3.md](syn/results-q3.md); q3-rpc1 845 LUT4 / 136 FF / 111.3 / 144.6 MHz meets §2 against ref-ao; `dfm run rtl-eq` passes (18, lockstep). Since 2026-11-30 the optimizer is on by default: default rpc1 = q3-rpc1-opt, 761 LUT4 / 118.2 / 155.5 MHz |
| Q4 | Pipelined shape vs perf_opt | done (met in Q6: rpc0-pl9-skid 3848 LUT4 / 144.7 MHz vs ref-po 3918 / 128.6). History: rpc0-pl9-skid (synthesis-algorithms C1+C2: II 1, 15 stages cut at 9 ns, skid buffers on get and put, one global enable; `fw_policy=auto`) takes 1 block/cycle, `dfm run rtl-eq-pl` passes; 4817 LUT4 + 2197 FF, 142.0 / 172.2 MHz. vs ref-po-ff area 0.74x (met), Fmax s6 0.99x (met), s8 0.92x (met); vs ref-po area 1.22x (missed; ref-po uses 32 LUT-RAM cells), Fmax 1.10x (met). Gap: area vs ref-po, the request carried through every stage (C3). [syn/results-algo.md](syn/results-algo.md) "C1", "C2" |
| Q5 | Shapes from outside the source; design-space sweep | done: [syn/results-q5.md](syn/results-q5.md). Unroll 1-16 placed, inputs registered and not, against the estimate: FF exact, LUT4 and MHz rank order agree within the unroll family. Known errors, bounded: period pnr/est 0.98-1.37 (S-box LUT4->PFUMX->L6MUX depth, short-path routing), LUT4 pnr/est 0.65-1.54 (no cone-depth term); they change 6% of goal picks, all between shape families (incl. the ref-ao goal). rpc0 registered: 13.1 MHz (est 12.0). Open: rpc1 now 106.6 MHz (was 117.3) |
| Q6 | Shape derived from a goal | done: [syn/results-q6.md](syn/results-q6.md). ref-po goal met (rpc0-pl9-skid 3848 LUT4 / 144.7 MHz vs 3918 / 129; FF +9%). ref-ao goal met (rpc1 722 LUT4 / 119.5 MHz vs 1033 / 115.1) with Q3 fix 3c back on by default (owner decision, 2026-12-01): the optimizer alone reached 653 LUT4 but only 106.7 MHz |
| Q7 | Write-up; consumer-facing docs | write-up done: [syn/comparison.md](syn/comparison.md), zuspec-synth vs hand RTL vs XLS on ECP5 (2026-12-01). Open: XLS with `pipeline_stages` at the pipelined point; consumer-facing docs |

- 2026-11-29: plan written. Open for the owner: targets (§2) and the
  run-lowering decisions D1-D3 (fw-hdl `run-lowering-plan.md` §3). D1
  doesn't block DES: `fw_des::run()` reads only its port calls and locals,
  so the D1 fallback is enough for Q2 (des-abstraction.md D-b).
- 2026-11-29: abstraction written (des-abstraction.md). `fw_des` has the
  shape param `rounds_per_cycle` (`tick` every N rounds), and `des_ks_step`
  and `des_round` are package functions. On rt-sv, `+des_rpc=1` gives 17.0
  cycles a block, area_opt's rate. Option A (hand-written shapes) is
  dropped, also as a yardstick.
- 2026-11-29: Q0 done. `syn/` (synth.yosys + `syn/pnr.py`, from
  fw-picorv32) measures five reference designs in 80 s; numbers and
  targets in [syn/results-q0.md](syn/results-q0.md). ref-ao: 1033 LUT4,
  115 / 149 MHz (speed 6 / 8), its critical path through area_opt's 16:1
  subkey select. ref-po: 3702 LUT4 + 2029 FF + 32 DPR16X4, 129 / 175 MHz,
  its critical path in the wrapper's `outstanding` counter. The `eq`
  benches (fw_des_top against each wrapper, 2652 requests) pass, and
  `rounds_per_cycle = 1` matches area_opt's 17.0 cycles a block. Next:
  Q1, which waits on run-lowering P1 in fw-hdl.
- 2026-11-29: Q1 done, with run-lowering P1 (fe-sv's `for` mapping). Also
  needed: package functions and tables in process blocks (fe-sv collects
  them; be-sv emits `function automatic` and `localparam` arrays).
  Details are in [syn/results-q1.md](syn/results-q1.md).
  - The permutations fold to 0 cells.
  - `des_round` maps like freecores' `crp` (226 against 261 LUT4).
  - The full iterative core from step() (`tests/q1`, 652 known answers
    pass) is 864 LUT4 + 125 FF, at 110 / 144 MHz. That is 16% fewer LUT4
    than ref-ao, at 4% lower Fmax.
  - Its critical path is the key schedule's rotate select in series with
    the round. Q3 should register the next shift.
  - Open: ECP5 wide-LUT mapping gives 554 or 864 LUT4 for the same round
    logic, depending on flattening.
  - Next: Q2, which waits on run-lowering P0 and P2-P5.
- 2026-11-29: Q2 started. Decisions taken for it (recorded in fw-hdl
  run-lowering-plan.md §3): D1 fallback (a lowered `run()` reads only
  crossings, locals and its own fields), D2 and D3 as proposed. First
  P0-min (the FW-E-EMIT-RUN gate under a lowering option), P2 and P3 on an
  accumulator; then P4, P5 and `fw_des` itself.
- 2026-11-29: P0-min, P2, P3 done in the packages: a `run()` in the D1
  subset lowers into its own module (`to_ir(lower_run=True)`; zuspec-synth
  `proc/from_core.py`, `passes/run_lower.py`), and the RTL matches rt-sv
  edge for edge on an accumulator (fw-hdl-fe-sv `tests/e2e/test_run_lower.py`).
  A waitless 16-round loop unrolls into one cycle. With a tick a round it
  becomes one round's datapath and a counter, and `fw_des`'s conditional
  tick gives n rounds a cycle. A `get` shares its cycle with the code after
  it, so the iterative shape should keep 17 cycles a block. Next: P5 (std
  get/put ports to pins, struct types, a folded param), P4 (reset), and
  `fw_des`.
- 2026-11-29: Q2 done, with run-lowering P4 and P5 (fw-hdl
  run-lowering-plan.md §9). `fw_des::run()` lowers unchanged: `src/rtl` is
  the `rtl` view (rounds_per_cycle 0; `rtl-rpc1/2/4/8`), with a rename
  shim onto the reference pins. `dfm run rtl-eq`: 18 benches pass against
  des_ao_rv, des_po_rv and fw_des_top. Against fw_des_top the pins match on
  every cycle (`+lockstep`). The rates are 2.0 cycles a block (rpc 0) and
  17.0 (rpc 1, area_opt's). QoR in [syn/results-q2.md](syn/results-q2.md):
  - q2-rpc1 is 1423 LUT4 + 318 FF, at 75.6 / 100.8 MHz. With proc's
    optimizer on, it is 1202 LUT4 at 84.9 / 112.1 MHz.
  - Against ref-ao (1033 LUT4, 115.1 / 149.1) and q1-iter (864, 110.3 /
    144.0) it is not yet close. The causes are:
    - the loop's `i++` sits after the tick, so two adders are in series
      with the key schedule and the round;
    - the get port's redundant 121-FF queue;
    - per-state muxes on every register.
  - Next: Q3 (register the next index, drop the pin port's queue, merge
    the state muxes).
- 2026-11-29: Q3 done (rounds_per_cycle 1). `fw_des::run()` is
  unchanged, and the fixes are in zuspec-synth's lowering (fw-hdl
  run-lowering-plan.md §10). Results in [syn/results-q3.md](syn/results-q3.md)
  (`dfm run -j 4 syn-q3`).
  - q3-rpc1 is 845 LUT4 + 136 FF at 111.3 / 144.6 MHz, 17 cycles a block.
    Against ref-ao that is 0.82× the LUT4 and 0.97× the Fmax, so the §2
    iterative row is met. It is also below q1-iter's 864 LUT4.
  - With the input pins registered (the get's cycle carries round 1 from
    `req`), it is 109.5 / 139.2 MHz.
  - With the optimizer on, it is 761 LUT4 at 118.2 / 155.5 MHz, ahead of
    ref-ao on both.
  - The fixes:
    - the loop index's step ahead of the tick, and its start ahead of the
      get's wait;
    - `SHIFT_T[16 - i]` folded into a table on `i`, and values of the
      index alone (`i == 0`, the shift tests) in registers;
    - no queue on the get port, and the put's item read from `lr`
      (FP: wires);
    - registers hold where their value is never read (clock enables).
  - `dfm run rtl-eq` (18, lockstep 0 differing), `smoke`, `q1` and `eq`
    pass.
  - Open: the optimizer still doesn't scale to rpc 0 (fix 5 not taken up).
    The get cycle's source select heads the critical path.
  - Next: Q4.
- 2026-11-30: the netlist optimizer is on by default for `run()` lowering
  (synthesis-algorithms-plan.md A6c, owner's yes): EmitSV `run_optimize`
  defaults to true with a 180 s budget (`run_optimize_budget_s`), and its
  SAT sweeps use pysat when it is installed, else dv-solve. The default
  rpc1 view is now q3-rpc1-opt (761 LUT4 / 131 FF, 118.2 / 155.5 MHz);
  rpc0 9542 LUT4 against 10428 unoptimized (syn/results-algo.md "## A6b.2").
  The Q3 fix-off views (`rtl-emit-rpc1-no*`) keep the optimizer off, as
  they measure what a general pass must recover. `rtl-eq` (18), `rtl-eq-opt`
  (3), `rtl-eq-fixoff` (6), `smoke`, `q1` and `eq` pass.

## §1 Starting point

- `src/spl/fw_des.svh`: `run()` gets a `des_req_t`, runs the key schedule
  and 16 rounds in one loop, puts a `des_rsp_t`. `decrypt` travels with
  each block; decryption rotates the key right, so no subkeys are stored.
  `params_t.rounds_per_cycle` (default 0: no waits) adds a `tick` every N
  rounds.
- `src/spl/fw_des_spl_pkg.sv`: permutations as constant-bound `for` loops
  over `localparam` tables; S-boxes as `SBOX_T[512]`.
- References (des-plan.md): area_opt, 17 cycles a block, no handshake;
  perf_opt, 1 block a cycle, 16 stages, no valid or stall, `decrypt`
  shared by all stages (a direction change drains the pipe), the key
  pipelined beside the data (`K_r0..K_r14`, 56 bits a stage). Both wrapped
  onto ready/valid (`des_ao_rv`, `des_po_rv`; perf_opt's wrapper adds a
  32×64 FIFO).
- fw-hdl today: `run()` is refused for lowering (`FW-E-EMIT-RUN`); fe-sv's
  `for` mapping drops loop bounds (run-lowering P1). Both are fixed by Q2's
  package work.

## §2 Metrics and targets

Flow: yosys `synth_ecp5` + nextpnr-ecp5, LFE5U-85F, speed 6 and 8, three
seeds each (as fw-picorv32's `syn/flow.yaml`), all open tools. Report
LUT4, FF, block RAM (DP16KD) and distributed RAM (TRELLIS_DPR16X4), Fmax,
cycles a block, Mblocks/s, and LUT×ns per block. Compare wrapped with
wrapped: every fw shape has the ready/valid handshake, so there is no
bare fw core. Report the bare references as a floor (what the handshake
costs), not as a target. perf_opt's wrapper FIFO may map to RAM, which the
LUT4 and FF counts miss. Report it, and give a second perf_opt row with
the FIFO forced to flip-flops, so a stall-based fw pipeline is compared
fairly. Vivado runs
are allowed for a second opinion, but only our summary numbers are
committed, never its reports.

Proposed targets (owner to confirm):

| Shape | Against | Area | Fmax | Rate |
|---|---|---|---|---|
| iterative | area_opt (wrapped) | LUT4 ≤ 1.1× | ≥ 0.9× | ≤ 17 cycles a block (rt-sv: 17.0; the lowering has to merge the handshake with rounds 1 and 16) |
| pipelined | perf_opt (wrapped, `DEPTH` ≥ 17) | LUT4 + FF ≤ 1.1× | ≥ 0.9× | 1 a cycle; no drain on direction change |

## §3 What decides the PPA

1. **Permutations are wires.** IP, FP, PC1, PC2, E and P are loops over
   constant tables. With constant indices they must fold to wiring: zero
   LUTs. Needs the `for` fix and unrolling with constant propagation.
2. **S-boxes are LUT logic.** An S-box is a 64×4 table indexed by six
   bits: the same logic as the reference's `case` statements. Check that
   the array lowers to a constant-table read, not a 512-entry mux.
3. **The key schedule.** Ours rotates a register by `SHIFT_T[i]` in
   either direction. Iterative: about a 5:1 mux per bit of `cd` (56),
   likely cheaper than area_opt's per-round subkey selection (48 bits ×
   about 16:1). Pipelined: the amount is constant per stage, leaving one
   2:1 direction mux per bit per stage on 56 bits. perf_opt pipelines the
   raw key (same flip-flops) and muxes 48 subkey bits, never rotating:
   about 128 more LUT inputs for us in total, unless the rotation folds
   into PC2's selection (Q1 checks).
4. **The handshake.** `get`/`put` lower to ready/valid. In the iterative
   shape a block should cost the 16 rounds plus at most one cycle for
   the handshake. Per-await cycles from the as-written scheduler must
   not add more.
5. **The shape.** As written, the loop has no wait: 16 rounds in one cycle
   (about perf_opt's logic without its registers, low Fmax). Iterative:
   one round's datapath reused, `lr`, `cd` and a round counter in
   registers. Pipelined: the loop unrolled, a register per round, II = 1,
   and a stall policy (a global enable or a skid buffer) where perf_opt
   has none.

## §4 Steps

- **Q0 Baseline.** Add the synthesis flow (`syn/`) for `des_ao_rv`,
  `des_po_rv` and the bare cores; fill the §2 table's reference rows.
  Import `synth.yosys` (dv-flow-libsynth: in `packages/`, but declared in
  no ivpm.yaml here, so declare it in the `dev` set). Take the `Pnr` and
  `Results` tasks from fw-picorv32's `syn/pnr.py`.
  Build des-plan step 3's side-by-side bench (`*-eq-ao`, `*-eq-po`):
  every lowered shape is checked with it against `fw_des` and a
  reference.
- **Q1 Round datapath first.** A test-only sync component that applies
  one round (`des_f`, `des_pc2`, `des_rot`) in `comb()`, lowered with
  today's fe-sv once run-lowering P1 (`for` fix) is in. Measure it
  against one reference round. It also needs fe-sv to inline package
  functions called from `comb()`, with loops over `localparam` arrays
  inside them; that is untested. Use the shared `des_round` and
  `des_ks_step`. Settles §3.1-3 before any process work:
  if permutations don't fold to wires here, no shape will be
  competitive.
- **Q2 `run()` lowers as written.** Packages: run-lowering P0-P5 (spec
  and rt-sv R1, the converter to `zuspec.synth.proc`, integration back
  into the module, reset, `fw_get_if`/`fw_put_if` ports). Here: an `rtl`
  view from the lowered `fw_des`, `rtl-eq` passes against `fw_des` and
  both references, edge for edge with rt-sv. QoR point: the
  single-cycle shape. The lowered port names come from P5: if `req`
  becomes `req_data`/`req_valid`/`req_ready`, the `rtl` view gets a
  rename shim onto the reference pins (des-abstraction.md §7).
- **Q3 Iterative.** `rounds_per_cycle = 1` (a `tick` between rounds; in
  the model now), to prove the scheduler keeps one round's datapath and a
  counter rather than unrolling. Then measure against area_opt; fix what §3.4 shows (cycles
  per handshake). Exit: the §2 iterative row met or explained.
- **Q4 Pipelined.** Packages: loop pipelining in `zuspec.synth.proc`,
  selected by annotations (run-lowering P7 plumbing) on two loops: II = 1
  on the outer `forever` body, so blocks overlap, and unroll with a
  register per iteration on the inner `for`, so each round is a stage.
  The inner one alone gives a pipelined datapath that still takes one
  block at a time. A stall policy is also needed. Measure against
  perf_opt, bare and wrapped; show mixed-direction streams at full rate.
  Exit: the §2 pipelined row met or explained.
- **Q5 Shapes from outside.** The shape (as-written, iterative,
  rounds per cycle, pipelined with depth) chosen in `flow.yaml`: the
  `rounds_per_cycle` param through `fw_param_override`, and the pipeline
  as IR annotations, with `run()` unchanged. Sweep unroll 1, 2, 4, 8, 16 × registered or not: an
  area-rate curve with both references on it.
- **Q6 Goal-derived.** Given a clock period and a rate in blocks per
  cycle, the lowering picks the shape with the delay engine (minimal user
  specification). Exit: the goal that matches each reference picks a
  shape on the curve at or below it.
- **Q7 Write-up.** The QoR table and curve in `docs/`, where we win
  and lose. In fw-hdl, the skill and spec examples show a lowered `run()`
  (run-lowering P8), with DES as the worked example.

## §5 Changing the packages from this project

- `packages/` holds git checkouts of the fw-hdl and Zuspec repositories
  (`fw-hdl`, `fw-hdl-spec`, `fw-hdl-fe-sv`, `fw-hdl-rt-sv`,
  `zuspec-fe-sv`, `zuspec-synth`, `zuspec-ir-core`, `zuspec-be-sv`, ...).
  Package changes are made there, on each repository's `main`, with that
  repository's own tests passing (see each package's AGENTS.md).
- The package design lives in fw-hdl: `docs/design/run-lowering-plan.md`
  (P-steps, decisions D1-D3) and `process-synthesis.md` for the shape
  engines. Update that plan's status as steps land, so the fw-hdl side
  stays the record.
- Other packets check out the same repositories. Pull before starting a
  step; commits and pushes are the owner's.
- Rules that apply in the packages: Zuspec IR is the front end's output
  (a second IR such as `proc.ir` only behind a converter); nothing
  XLS-specific outside the XLS engine adapter; Verilator only (no `%p`);
  no vendor tool output in any repository.

## §6 Risks

- Permutations or S-boxes not folding (Q1) would sink every shape; Q1 is
  first for that reason.
- T1/R1 read timing (run-lowering D1): skipping it miscompiles against
  simulation.
- Loop pipelining is new engine work in `zuspec.synth.proc`; its size is
  unknown until Q3 shows how the scheduler treats this loop.
- Stall policy: a global enable costs fanout on 16 × 120 registers; a
  skid buffer costs area. Compare both against perf_opt's FIFO wrapper.
- Wrapper accounting: compare bare with bare and wrapped with wrapped.
