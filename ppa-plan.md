# fw-des: competitive PPA from `run()`

Plan, 2026-11-29. Goal: from the one process-level `fw_des::run()` (16
rounds as a plain loop), lower shapes that match freecores' hand-written
cores: area_opt (iterative) on area, perf_opt (16-stage pipeline) on
throughput, at comparable Fmax. The package work this needs is done from
this project (§5), following fw-hdl's
`docs/design/run-lowering-plan.md`.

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
| Q0 | Baseline QoR of the references; side-by-side bench | not started |
| Q1 | Round datapath QoR through today's `step()` lowering | not started |
| Q2 | `run()` lowers as written (packages: run-lowering P0-P5) | not started |
| Q3 | Iterative shape vs area_opt | not started |
| Q4 | Pipelined shape vs perf_opt | not started |
| Q5 | Shapes from outside the source; design-space sweep | not started |
| Q6 | Shape derived from a goal | not started |
| Q7 | Write-up; consumer-facing docs | not started |

- 2026-11-29: plan written. Open for the owner: targets (§2) and the
  run-lowering decisions D1-D3 (fw-hdl `run-lowering-plan.md` §3).

## §1 Starting point

- `src/spl/fw_des.svh`: `run()` gets a `des_req_t`, runs the key schedule
  and 16 rounds in one loop with no waits, puts a `des_rsp_t`. `decrypt`
  travels with each block; decryption rotates the key right, so no
  subkeys are stored.
- `src/spl/fw_des_spl_pkg.sv`: permutations as constant-bound `for` loops
  over `localparam` tables; S-boxes as `SBOX_T[512]`.
- References (des-plan.md): area_opt, 17 cycles a block, no handshake;
  perf_opt, 1 block a cycle, 16 stages, no valid or stall, `decrypt`
  shared by all stages (a direction change drains the pipe). Both wrapped
  onto ready/valid (`des_ao_rv`, `des_po_rv`; perf_opt's wrapper adds a
  32×64 FIFO).
- fw-hdl today: `run()` is refused for lowering (`FW-E-EMIT-RUN`); fe-sv's
  `for` mapping drops loop bounds (run-lowering P1). Both are fixed by Q2's
  package work.

## §2 Metrics and targets

Flow: yosys `synth_ecp5` + nextpnr-ecp5, LFE5U-85F speed 6, three seeds
(as fw-picorv32), all open tools. Report LUT4, FF, Fmax, cycles a block,
Mblocks/s, and LUT×ns per block. Each core bare and wrapped. Vivado runs
are allowed for a second opinion, but only our summary numbers are
committed, never its reports.

Proposed targets (owner to confirm):

| Shape | Against | Area | Fmax | Rate |
|---|---|---|---|---|
| iterative | area_opt (wrapped) | LUT4 ≤ 1.1× | ≥ 0.9× | ≤ 17 cycles a block |
| pipelined | perf_opt (wrapped, `DEPTH` ≥ 17) | LUT4 + FF ≤ 1.1× | ≥ 0.9× | 1 a cycle; no drain on direction change |

## §3 What decides the PPA

1. **Permutations are wires.** IP, FP, PC1, PC2, E and P are loops over
   constant tables. With constant indices they must fold to wiring: zero
   LUTs. Needs the `for` fix and unrolling with constant propagation.
2. **S-boxes are LUT logic.** An S-box is a 64×4 table indexed by six
   bits: the same logic as the reference's `case` statements. Check that
   the array lowers to a constant-table read, not a 512-entry mux.
3. **The key schedule.** Ours rotates a register by `SHIFT_T[i]` in
   either direction. Iterative: a small mux per bit, likely cheaper than
   area_opt's per-round subkey selection. Pipelined: the amount is a
   constant per stage, leaving one 2:1 direction mux per bit per stage.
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
  Build des-plan step 3's side-by-side bench (`*-eq-ao`, `*-eq-po`):
  every lowered shape is checked with it against `fw_des` and a
  reference.
- **Q1 Round datapath first.** A test-only sync component that applies
  one round (`des_f`, `des_pc2`, `des_rot`) in `comb()`, lowered with
  today's fe-sv once run-lowering P1 (`for` fix) is in. Measure it
  against one reference round. Settles §3.1-3 before any process work:
  if permutations don't fold to wires here, no shape will be
  competitive.
- **Q2 `run()` lowers as written.** Packages: run-lowering P0-P5 (spec
  and rt-sv R1, the converter to `zuspec.synth.proc`, integration back
  into the module, reset, `fw_get_if`/`fw_put_if` ports). Here: an `rtl`
  view from the lowered `fw_des`, `rtl-eq` passes against `fw_des` and
  both references, edge for edge with rt-sv. QoR point: the
  single-cycle shape.
- **Q3 Iterative.** First by source, `tick(this)` in the loop body
  (cycle boundaries are canonical domain operations), to prove the
  scheduler keeps one round's datapath and a counter rather than
  unrolling. Then measure against area_opt; fix what §3.4 shows (cycles
  per handshake). Exit: the §2 iterative row met or explained.
- **Q4 Pipelined.** Packages: loop pipelining in `zuspec.synth.proc`
  (unroll, a register per iteration, II = 1, a stall policy), selected by
  an annotation on the loop (run-lowering P7 plumbing). Measure against
  perf_opt, bare and wrapped; show mixed-direction streams at full rate.
  Exit: the §2 pipelined row met or explained.
- **Q5 Shapes from outside.** The shape (as-written, iterative,
  rounds per cycle, pipelined with depth) chosen in `flow.yaml` and
  applied as IR annotations, with `run()` unchanged (the `tick` from Q3
  removed). Sweep unroll 1, 2, 4, 8, 16 × registered or not: an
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
