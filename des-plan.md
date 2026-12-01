# fw-des plan

Goal: implement freecores/des with fw-hdl as a process-level description,
set up like fw-picorv32, and verify it side by side against the reference.

## Status (2026-12-01)

| Step | State |
|---|---|
| 1. Skeleton: ivpm.yaml, flow.yaml, reference (ivpm, pinned), vectors, rv wrappers | done: `dfm run ref-smoke` passes (3 cases), `dfm run lint-rtl` runs |
| 2. Class model `fw_des` (src/spl) and pin top (src/spl-rtl) | done, ported to the canonical API (fw-hdl-spec / rt-sv) 2026-11-29, shape param added |
| 3. Side-by-side bench (`spl-eq-ao`, `spl-eq-po`) | done 2026-11-29: `dfm run eq` passes (4 cases); `dfm run smoke` passes all 11 |
| 4. Lowering → `rtl` view, `rtl-eq` | replaced by [ppa-plan.md](ppa-plan.md) Q2: `run()` lowering from this project (fw-hdl `run-lowering-plan.md`); option A's hand-written shapes are dropped ([des-abstraction.md](des-abstraction.md) §5) |
| 5. Synthesis QoR vs area_opt / perf_opt | done: both hand-RTL goals met ([ppa-plan.md](ppa-plan.md) Q0-Q7); summary in [syn/comparison.md](syn/comparison.md) |
| 6. Triple DES (des3) | later |

The reference is not copied into the repo. ivpm fetches freecores/des into
`packages/des` at a pinned commit, and the flow derives the compiled copy and
the vectors from it at build time (`src/ref/UPSTREAM.md`).

## Assessment: should the reference be wrapped?

Yes. Both cores are now wrapped onto ready/valid pins (`des_ao_rv`,
`des_po_rv`). The wrappers pass all 326 vectors in both directions under
random gaps and backpressure.

### Why

Neither upstream core has a handshake, and the two expose different
protocols:

- **area_opt** (`des`, iterative). There is no reset, start or done. The caller
  drives `roundSel` 0..15 and holds `desIn`/`key`/`decrypt` for all 16 cycles.
  `desOut` is valid combinationally only in the `roundSel == 15` cycle. The
  L/R registers load every cycle, so the core cannot stall partway through a
  block.
- **perf_opt** (`des`, 16-stage pipeline). It has no valid and no stall. A
  block on `desIn` at edge E is on `desOut` after E+16.

The fw-hdl design will present std ready/valid pins (`fw_rv_if`, fw-hdl-spec
std): a target on the request, an initiator on the response, named `<ep>`,
`<ep>_valid`, `<ep>_ready`. With the references on the same pins:

- one driver feeds the model and a reference identically, and the scoreboard
  compares the two response streams in order;
- the comparison is at transaction level, not cycle level. The fw design's
  latency and throughput come out of lowering, so cycles per block and latency
  become QoR numbers to report against area_opt (17 cycles a block) and
  perf_opt (1 a cycle).

### Interface

```
des_req_t = { decrypt:1, key:56, data:64 }   // 121 bits, req / req_valid / req_ready
des_rsp_t = { data:64 }                       // rsp / rsp_valid / rsp_ready
```

The key is the 56-bit key without parity bits, as upstream takes it. The
types are in `des_rv_pkg`, so the model and the wrappers share them.

### What the wrappers do

- `des_ao_rv`: latches the request, runs `roundSel` 0..15, and captures
  `desOut` in a one-entry output register. It takes a request only while
  that register is empty or being emptied, because the core cannot stall.
  Accept at E, `rsp_valid` after E+16, next accept at E+17.
- `des_po_rv`: a valid shift register runs beside the pipeline, results go
  into an output FIFO (`DEPTH` = 32, a power of 2), and an `outstanding`
  counter drops `req_ready` before the FIFO can overflow, since the pipeline
  cannot be stalled.

### Findings

- **perf_opt does not pipeline `decrypt`.** `key_sel` applies it to all 16
  subkeys at once, so changing it corrupts every block in flight. `des_po_rv`
  holds it in `mode` and takes a request in the other direction only when no
  block in stages 0..14 would see the switch. A mixed enc/dec stream drains the
  pipeline at each switch (652 blocks in random direction order: ~7.9k cycles;
  grouped: 686). A mutation that widens the window by one stage fails the bench.
  The fw model should carry `decrypt` with each block (it is part of
  `des_req_t`), so it has no such restriction. That makes it a fair point of
  comparison, not a bug in the model.
- **area_opt does not elaborate as shipped**: `key_sel` vs `key_selh`
  ([UPSTREAM.md](src/ref/UPSTREAM.md)). Shimmed.
- **Verilator mis-simulates upstream's `always @(addr)` sboxes** under
  `--timing`. The flow compiles a copy derived at build time
  (`gen_sim.py`) that uses `@(*)`. The same copy suits synthesis.
- area_opt and perf_opt share module names (`des`, `key_sel`), so a compile
  takes one of them. An `*-eq` bench compares the model against one
  reference at a time.

### For synthesis comparisons

Wrapper overhead is small for area_opt (the request latch, an output
register and control). For perf_opt it is significant (a 32×64 FIFO).
Report the bare cores as well as the wrapped ones, or synthesize `des_po_rv`
with a small `DEPTH` (≥17 for full rate).

## Step 2 (done): the class model

Ported to the canonical API on 2026-11-29 (fw-hdl-spec, simulated on
fw-hdl-rt-sv). fw-hdl's pre-2026-11 front end, its `src/` rv kit and the
`fw.hdl.lower` flow are gone (fw-hdl branch `legacy`); nothing here uses them.

- `src/spl/fw_des_spl_pkg.sv`: the FIPS 46 tables as `localparam` arrays
  (S-boxes flattened to `SBOX_T[512]`) and pure package functions `des_ip`,
  `des_fp`, `des_pc1`, `des_pc2`, `des_rot`, `des_f`. Constant-bound `for`
  loops only. `des_ks_step` (one key-schedule step, either direction) and
  `des_round` (one Feistel round) are shared by the process and ppa-plan Q1's
  round component. Imports `fw_hdl_pkg` and `fw_hdl_std_pkg`.
- `src/spl/fw_des.svh`: `fw_des extends fw_component implements fw_run_if`,
  `` `fw_component_utils ``, `fw_port`s `req` (`fw_get_if #(des_req_t)`) and
  `rsp` (`fw_put_if #(des_rsp_t)`) made with `create`. `run()` gets a request
  through `req.get_if()`, runs the 16 rounds as one loop with no waits, and
  puts the result. Decryption runs the key schedule backwards (rotate right
  by the shift of round 17-r), so no subkeys are stored and `decrypt` travels
  with each block. `params_t.rounds_per_cycle` (default 0, none) puts a
  `tick` after every N rounds: the shape knob (des-abstraction.md D-d).
- `src/spl-rtl/fw_des_top.sv`: a class top `fw_des_top_c` (clock and reset
  domains; reset driven from an `fw_input`; a mirror `req` and a bundle `rsp`
  of std's `fw_rv_if`), with std's `fw_rv_get_ep` on `req` (`ready` only while
  `fw_des` waits in `get`) and `fw_rv_initiator` on `rsp`. The module
  `fw_des_top` keeps the des_*_rv pins and joins them to the class signals
  with rt-sv's `fw_pin_bridge` (the clock pin drives the clock domain). It
  calls rt-sv's internal `__fw_rt::elaborate`, as fw-hdl's wb_xtor mixed
  bench does; rt-sv has no public entry yet. One instance per simulation.
- `tests/spl/flow.yaml`: `spl-smoke` runs the reference smoke bench with
  `DES_RV_DUT=fw_des_top`: random gaps and backpressure (1634 cycles for 652
  blocks; 1613 on the old kit), and a no-gap stream with mixed directions
  (1305 cycles; 1308 before), about 2 a block. That is the rate the sim
  endpoints give a zero-time model, not a hardware figure. `spl-rpc1`
  (`+des_rpc=1`, no gaps): 11085 cycles, 17.0 a block, area_opt's rate.
  `spl-rpc4` (4 rounds a cycle, random gaps): 3559 cycles.

## Lowering and PPA: where they went (2026-11-29)

`run()` lowers as written through fw-hdl's `docs/design/run-lowering-plan.md`
(P0-P5), with `fw_des` as its first consumer. The shapes and the QoR work
are in [ppa-plan.md](ppa-plan.md), and the abstraction they rest on is in
[des-abstraction.md](des-abstraction.md). The step-4 options A, B and C
listed earlier on 2026-11-29 are settled: neither the hand-written
`step()` shapes (A) nor waiting (B). Instead DES drives the `run()`
lowering (close to C, without process networks).

## Step 3 (done): the side-by-side bench

- `tests/eq/des_rv_eq_tb.sv`: one request stream into A (`fw_des_top`;
  later the lowered netlist) and B (a reference wrapper), each with its
  own random gaps and backpressure; responses compared in order. The
  stream is both directions of the 326 known-answer vectors, which are
  also checked on both sides, then `+n_rand` (2000) random keys, blocks
  and directions.
- `tests/eq/flow.yaml`: one image per reference (`spl-eq-ao-img`,
  `spl-eq-po-img`) and four cases: `spl-eq-ao` and `spl-eq-po` (random
  timing), `spl-eq-ao-rpc1` (`rounds_per_cycle = 1`, full rate: A's
  last response at cycle 45085, B's at 45086) and `spl-eq-po-stream`
  (one direction at a time, full rate).
- The ECP5 baseline of the references (ppa-plan Q0) is in
  [syn/results-q0.md](syn/results-q0.md).

## Decisions (2026-11-27)

- **Key:** 56-bit on the fw interface, as upstream and the wrappers take it.
  No parity bits.
- **Equivalence benches:** one image per reference (`*-eq-ao`, `*-eq-po`),
  not a single default reference.
- **Lowering targets:** both shapes from the one process-level source: an
  iterative datapath (one round per cycle, judged against area_opt) and a
  fully pipelined one (one block per cycle, judged against perf_opt). Steps 4
  and 5 are done only when both exist and are compared. If lowering cannot
  yet choose the shape, do iterative first and record the gap. Carried out
  by ppa-plan Q3 (iterative) and Q4 (pipelined).
