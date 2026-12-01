# fw-des: the abstraction

Design, 2026-11-29. How `fw_des` is written against the canonical fw-hdl
API (fw-hdl-spec) so that one source gives cores that compete on PPA with
freecores' hand-written ones. The steps are in [ppa-plan.md](ppa-plan.md),
and the package work they need is in fw-hdl's
`docs/design/run-lowering-plan.md`.

## User benefit

A user of the IP instantiates one component, `fw_des`, and picks its shape
with a param or a flow option: the area_opt-class iterative core, a
k-rounds-a-cycle core, or the perf_opt-class pipeline. They never edit or
pick between source variants. Every shape takes blocks in either direction
and under any key back to back, has a ready/valid handshake, and is
checked against the same class model. The class model is the source, so
there is no separate reference to drift.

## §1 Layers

| Layer | What | Where | Lowers to |
|---|---|---|---|
| Payloads | `des_req_t {decrypt, key[56], data[64]}`, `des_rsp_t {data[64]}` | `src/ref/des_rv_pkg.sv` (shared with the reference wrappers) | port data types |
| Algorithm | FIPS 46 tables (`localparam`) and pure functions: `des_ip`, `des_fp`, `des_pc1`, `des_pc2`, `des_f`, `des_ks_step`, `des_round` | `src/spl/fw_des_spl_pkg.sv` | logic: wires for the permutations, LUTs for the S-boxes |
| Process | `fw_des`: `implements fw_run_if`; `run()` = get, 16 rounds over locals, put | `src/spl/fw_des.svh` | the datapath and its control (run-lowering P2-P5) |
| Shape | `params_t.rounds_per_cycle` (cycle boundaries as `tick`); later, a pipeline annotation | the param; P7 annotations | where the registers go |
| Binding | `fw_port #(fw_get_if)` / `fw_port #(fw_put_if)` bound to std's `fw_rv_get_ep` / `fw_rv_initiator` (simulation); to ready/valid pins (lowered) | `src/spl-rtl/fw_des_top.sv` | pins `req*`, `rsp*` |

Only the process and the shape say anything about cycles, and only the
shape says where registers go.

## §2 Decisions and why

**D-a: API ports, not crossings or a bundle.** `fw_des` sees
`fw_get_if #(des_req_t)` and `fw_put_if #(des_rsp_t)`: protocol-neutral
std APIs. The pins come from the binding, not from the component.
- A `fw_rv_if` bundle with `step()`/`comb()` would fix the handshake and
  the shape in the source: that is option A, which is dropped.
- Task-sync crossings (`fw_to_sync`/`fw_from_sync`) belong to a
  component whose sync side is its own `step()`/`comb()`. `fw_des` has no
  sync code, so it would be using them for the wrong job.
- Cost: lowering needs run-lowering P5 (API ports in `run()` lower to
  ready/valid pins). That is the plan's first named consumer, so it isn't
  extra work.

**D-b: all state in locals of `run()`.** The process has no fields and
reads no signal or `step`-written state.
- So D1 of run-lowering (T1 vs R1 read timing) can't change its result:
  the D1 fallback ("`run()` reads crossings, locals and its own fields
  only") is enough.
- And D2 (field reset) doesn't arise: every register the lowering makes
  is a local, live only between a `get` and its `put`, and needs no reset
  value. The control state (which round) is reset, as proc resets a
  process to its first statement.

**D-c: the key and direction travel with each block.** No shared mode or
key register, unlike perf_opt's `decrypt`.
- This costs nothing against perf_opt. Its key is pipelined too
  (`key_sel.v`, `K_r0..K_r14`, 56 bits a stage), so the flip-flops match.
- It removes perf_opt's drain on a direction change.
- A key-caching variant (one key register, blocks carry only data and
  direction) would save 56 FF a stage, about 840 in the pipeline. It is a
  later param, only if a user needs key-stationary throughput. It is not
  needed for parity.

**D-d: shape by param now, by annotation later.**
- `rounds_per_cycle = N` puts `fw_clock_domain::tick(this)` after every N
  rounds except the last. `tick` is a canonical domain operation and a
  cycle boundary for the as-written scheduler (run-lowering §5). So
  iterative and k-rounds-a-cycle shapes need no new engine: they lower once
  P0-P5 are in, which is the earliest QoR point.
- The param is constant at elaboration, so the conditions fold. An
  integrator sets it from outside with `fw_param_override` (the bench does,
  from `+des_rpc=N`), so the source doesn't change.
- The pipeline can't be made with ticks, since blocks have to overlap. It
  is an annotation that the engine reads (§4).
- When goal-driven shaping lands (ppa-plan Q6), the param stays as the
  explicit override.

**D-e: one `run()`, not a network.** Splitting the key schedule and the
data path into two processes adds a handshake between them and buys
nothing: they advance in lockstep. Process networks (process-synthesis S
steps) are not needed for DES.

**D-f: the reference is the class.** The same `fw_des` simulates on
fw-hdl-rt-sv behind std endpoints (`fw_des_top`) and is the source of
every lowered shape. The `*-eq` benches check each shape against it and
against freecores.

## §3 The datapath forms that decide PPA

1. **Permutations** (IP, FP, PC1, PC2, E, P) are constant-bound loops over
   `localparam` tables: `y[63-i] = x[64-T[i]]`. Unrolled with constants
   propagated, each is wiring and costs zero LUTs. This needs run-lowering
   P1 (fe-sv drops `for` bounds today) and inlining of package functions.
   ppa-plan Q1 checks it first.
2. **S-boxes**: `SBOX_T[{3'(b), six[5], six[0], six[4:1]}]`. Once the `b`
   loop is unrolled, the top three index bits are constant, so each read is
   a 64×4 table on six variable bits. That is the same function as the
   reference's `case`, and it must not lower as a 512-way mux. ECP5 maps a
   6-input function to four LUT4s plus two PFUMXes, the same for both
   designs.
3. **Key schedule as a recurrence.** `cd = des_ks_step(cd, i, decrypt)`,
   then `des_pc2(cd)`.
   - *Iterative:* the `cd` register's next value is one of PC1(key),
     rotate left by 1 or 2, or rotate right by 1 or 2 (from the round's
     constants and the direction), about a 5:1 mux a bit (56 bits).
     area_opt selects every subkey bit among 16 round positions plus the
     direction (`key_sel`: 48 bits × about a 16:1 mux), which is larger.
     This is where the iterative shape can beat area_opt on LUTs.
   - *Pipelined:* round *i*'s shifts are constants, so each stage is wiring
     plus one 2:1 direction mux a bit: 56 bits, against perf_opt's 48
     (its subkeys select straight from the stage's key, never rotating).
     That is 8 × 16 = 128 more LUT inputs, under 1% of the core. Folding
     the rotation into PC2's selection would remove it. That is a known
     optimization, not a source change. Done (synthesis-algorithms C3.3):
     zuspec-synth's pipeliner folds permutation chains onto their source;
     on rpc0-pl9-skid it saved 994 LUT4 (the measured mux cost was far
     above this estimate: one LUT per key bit per stage).
4. **The round** is `des_round(lr, k)`: E (wires), XOR with the subkey,
   the S-boxes, P (wires), XOR with L. That is perf_opt's round exactly.
   One shared function serves the process and ppa-plan Q1's test
   component.
5. **Handshake.** In the iterative shape a block takes 17 cycles, from
   one accept to the next. Measured on rt-sv with `+des_rpc=1`: 11085
   cycles for 652 back-to-back blocks, 17.0 a block, area_opt's rate. The
   lowering has to keep that: `get`'s cycle carries round 1, and round 16
   with FP is in `put`'s cycle.

## §4 Shapes

| Shape | How it's asked for | Registers | Rate | Judged against |
|---|---|---|---|---|
| as written | `rounds_per_cycle = 0` (default) | handshake only | 1 block a cycle, 16 rounds of logic in one path: low Fmax | none: proves the path (ppa-plan Q2) |
| iterative | `rounds_per_cycle = 1` | `lr` 64, `cd` 56, `decrypt`, round counter | 17 cycles a block | area_opt wrapped (17) |
| k rounds a cycle | `rounds_per_cycle = 2, 4, 8` | as iterative | 16/k + 1 cycles a block | the area-rate curve (ppa-plan Q5) |
| pipelined | annotation on the `forever` body: II = 1; the inner `for` unrolled, a register per round (run-lowering P7 and a new engine) | 121 a stage × 15 boundaries, plus a stall policy | 1 block a cycle, no drain | perf_opt wrapped (`DEPTH` ≥ 17) |

The pipeline annotation goes on two loops: II = 1 on the outer `forever`
(so blocks overlap) and unroll-and-register on the inner `for` (so each
round is a stage). An annotation on the inner loop alone gives a pipelined
datapath that still takes one block at a time. The stall policy (a global
enable, or skid buffers) is an engine choice. A global enable fans out to
about 1800 flip-flops. ppa-plan §6 compares the two.

Settled by synthesis-algorithms C1: `(* fw_ii = 1 *)` on the `forever`
(or EmitSV `run_loop_attrs: "0:fw_ii=1;0.0:fw_unroll"`), with the stages cut
by a delay model at a period, not one per round: at 9 ns on ECP5 speed 6 the
16 rounds fit 15 stage boundaries (view `rtl-emit-rpc0-pl9`; 4889 LUT4 +
2010 FF, 116 MHz, 1 block a cycle). The stall policy is the global enable
for now; the SV still carries the whole 121-bit request a stage (yosys
trims the unread bits).

## §5 What this replaces

- **Option A** (hand-written `step()` shapes) is dropped, as a deliverable
  and as a yardstick. freecores is the yardstick, and ppa-plan Q1's round
  component measures one hand-shaped round.
- The legacy front end's conventions (`(* fw_ii *)` read but not acted on,
  `fw_runnable`, `fw.hdl.lower`) are gone. `tick` and P7's annotations take
  their place.

## §6 Dependencies

- **Simulation (now):** fw-hdl-spec (`fw_hdl_std_pkg`, `std-sv`) and
  fw-hdl-rt-sv (`fw_hdl_pkg`, `fw_pin_bridge`), through the fw-hdl
  umbrella in `ivpm.yaml`.
- **Lowering (Q2 onward):** fw-hdl-fe-sv (`Elaborate` with `lower: true`,
  `EmitSV`), zuspec-synth (`proc`), zuspec-be-sv. The fw-hdl umbrella pulls
  them in, so no new ivpm entries are needed.
- **Synthesis (Q0, done):** dfm's `synth.yosys` (dv-flow-libsynth,
  declared in the `dev` set from github.com/dv-flow) and `syn/pnr.py`
  (from fw-picorv32's).

## §7 Open

- ~~The lowered port names.~~ Settled 2026-11-29 (run-lowering P5): a
  lowered std port `p` is `p_valid`/`p_ready`/`p_data`, after the crossing
  and `fw_rv_if` convention, and the domains' pins are `clk`/`rst`. So the
  `rtl` view has a rename shim, `src/rtl/fw_des_rtl.sv`, onto the
  reference pins (`req`, `req_valid`, `req_ready`, `rsp`, ...,
  `clock`/`reset`). It is wiring only.
- ~~Whether the as-written scheduler keeps the 17-cycle iterative rate
  (§3.5).~~ Settled 2026-11-29: it does. The lowered `fw_des` with
  `rounds_per_cycle = 1` returns its last of 2652 full-rate blocks at cycle
  45085, as fw_des_top on rt-sv (and des_ao_rv at 45086): 17.0 cycles a
  block. The get's cycle carries round 1 (the item is used in the cycle it
  is taken), and the put costs one edge, which is the 17th cycle. With
  `rounds_per_cycle = 0` it is 2 cycles a block (5305 cycles). Both are
  pin for pin the class model's, every cycle (`rtl-eq-spl-*`, lockstep).
- Package functions with loops over `localparam` arrays (§3.1): settled
  for SV emission by Q1 (syn/results-q1.md). fe-sv maps them to
  `proc_funcs`/`proc_consts`, be-sv emits them, and yosys unrolls them to
  wires. The proc engine (run-lowering P2) still has to inline them.
