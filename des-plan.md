# fw-des plan

Goal: implement freecores/des with fw-hdl as a process-level description,
set up like fw-picorv32, and verify it side by side against the reference.

## Status (2026-11-27)

| Step | State |
|---|---|
| 1. Skeleton: ivpm.yaml, flow.yaml, reference (ivpm, pinned), vectors, rv wrappers | done: `dfm run ref-smoke` passes (3 cases), `dfm run lint-rtl` runs |
| 2. Class model `fw_des` (src/spl) and pin top (src/spl-rtl) | done: `dfm run spl-smoke` passes (2 cases); `dfm run smoke` runs all 5 |
| 3. Side-by-side bench (`*-eq-ao`, `*-eq-po`) | next |
| 4. Lowering → `rtl` view, `rtl-eq` | |
| 5. Synthesis QoR vs area_opt / perf_opt | |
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

The fw-hdl design will present fw rv pins: a `fw_rv_target_xtor` on the
request, a `fw_rv_initiator_xtor` on the response, named `<ep>`,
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

- `src/spl/fw_des_spl_pkg.sv`: the FIPS 46 tables as `localparam` arrays
  (S-boxes flattened to `SBOX_T[512]`) and pure package functions `des_ip`,
  `des_fp`, `des_pc1`, `des_pc2`, `des_rot`, `des_f`. Constant-bound `for`
  loops only, which is in the lowerable subset (and XLS's).
- `src/spl/fw_des.svh`: `fw_des extends fw_component implements fw_runnable`,
  `fw_port`s `req` (get, `des_req_t`) and `rsp` (put, `des_rsp_t`). `run()`
  gets a request, runs the 16 rounds as one loop with no waits, and puts the
  result. Decryption runs the key schedule backwards (rotate right by the
  shift of round 17-r), so no subkeys are stored and `decrypt` travels with
  each block.
- `src/spl-rtl/fw_des_top.sv`: the des_*_rv pins, `fw_rv_target_xtor` /
  `fw_rv_initiator_xtor`, and a hand-written bind class. The
  `fw_root_bind_port` macro cannot be used here: the ports share their names
  with the pins, and under Verilator a bare `req` in the bind class resolves
  to the pin. The bind uses `this.req`.
- `tests/spl/flow.yaml`: `spl-smoke` runs the reference smoke bench with
  `DES_RV_DUT=fw_des_top`: random gaps and backpressure (1613 cycles for 652
  blocks), and a no-gap stream with mixed directions (1308 cycles, about 2 a
  block; the rate the sim transactors give a zero-time model, not a hardware
  figure).

## Next: step 3, the side-by-side bench, then step 4

- `*-eq-ao` and `*-eq-po`: one bench drives the same request stream into
  `fw_des_top` and one reference and compares the two response streams.
- Step 4 risk: the rv kit `fw_des_top` uses (`fw-hdl/src/std/rv`) is the old
  style: a task interface (`fw_rv_*_xtor_if.sv`) with a ring-buffer FIFO over
  an unpacked `mem[]`, `int` counters and `$urandom_range` gap knobs, plus a
  synthesizable `*_xtor_core.sv`. The FIFO and counters are on every path, so
  `fw.hdl.lower.Lower` will probably reject it (untested). The Wishbone examples in
  fw-hdl (`examples/wb_xtor`, `wb_initiator`) use the new style: endpoints over
  task/sync crossings (`fw_rv_put_ep`/`fw_rv_get_ep`, or the canonical
  `fw_rv_initiator`/`fw_rv_target` in fw-hdl-spec). Those lower only through
  the sync/fe-sv emitters, not `Lower`, and not with a process like `fw_des`
  behind them. No fw-hdl design doc schedules the rv kit's migration
  (`sync-task-domains.md` says it is unaffected). The only path known to lower
  with `Lower` today is fw-picorv32's: a FIFO-less, knob-free task interface
  (`wb_initiator_xtor_if.sv`) beside the existing core. Open: fix this in
  fw-hdl (update the rv kit) or locally in fw-des.
- Shape control (decision below): `(* fw_ii=N *)` is read but not yet acted on.
  Today the shape follows the waits: a `tick(1)` in the round loop gives one
  round per cycle; no waits gives a combinational chain, which the `delay`
  scheduling engine can cut into a pipeline. The model has no waits, so it
  states neither shape.

## Decisions (2026-11-27)

- **Key:** 56-bit on the fw interface, as upstream and the wrappers take it.
  No parity bits.
- **Equivalence benches:** one image per reference (`*-eq-ao`, `*-eq-po`),
  not a single default reference.
- **Lowering targets:** both shapes from the one process-level source: an
  iterative datapath (one round per cycle, judged against area_opt) and a
  fully pipelined one (one block per cycle, judged against perf_opt). Steps 4
  and 5 are done only when both exist and are compared. If lowering cannot
  yet choose the shape, do iterative first and record the gap.
