# fw-des

DES ([freecores/des](https://github.com/freecores/des)) written with fw-hdl,
following fw-picorv32: a process-level class model, written against the
canonical fw-hdl API (fw-hdl-spec) and simulated on fw-hdl-rt-sv, on
ready/valid pins, verified side by side against the reference core.

Plan, assessment and status: [des-plan.md](des-plan.md). The abstraction: [des-abstraction.md](des-abstraction.md); the PPA plan: [ppa-plan.md](ppa-plan.md).

Results: [syn/comparison.md](syn/comparison.md), one page comparing the lowered `fw_des::run()` (zuspec-synth) against the hand-coded reference RTL and XLS on ECP5. In short: iterative shape -30% LUT4 / -49% FF at the same Fmax as area_opt; pipelined shape at area parity with perf_opt and +12% Fmax.
On the sky130 ASIC PDK (placed, routed, with power): [syn/comparison-sky130.md](syn/comparison-sky130.md). Same rankings: iterative -9% area / -49% FF / -20% power at ref-ao's period; pipelined -23% area, -15% period, -33% power vs perf_opt.

## Layout

- `src/ref/`: the reference wrappers. The core itself comes from ivpm
  (`packages/des`, pinned in `ivpm.yaml`); the flow derives the copy it compiles
  (`gen_sim.py`, [UPSTREAM.md](src/ref/UPSTREAM.md)).
  - `des_rv_pkg.sv`: the stream payloads (`des_req_t`, `des_rsp_t`), shared with the fw model.
  - `des_ao_rv.sv`, `des_po_rv.sv`: the area- and performance-optimized cores on ready/valid pins.
- `tests/vectors/`: `gen_vectors.py` extracts the 326 known-answer vectors from the upstream bench into `des_vectors.svh` at build time.
- `tests/ref/`: a self-checking ready/valid bench for the wrappers.
- `src/spl/`: the fw-hdl process-level model (`fw_des`, `fw_des_spl_pkg`).
- `src/spl-rtl/`: `fw_des_top`, the model on the wrappers' pins through std's rv endpoints (`fw_rv_get_ep`, `fw_rv_initiator`) and rt-sv's `fw_pin_bridge`.
- `tests/spl/`: the same bench on `fw_des_top`.
- `src/rtl/`: `fw_des::run()` lowered to RTL as written (the `rtl` view; ppa-plan.md Q2): the lowering top `fw_des_rtl_pkg.sv` (`rounds_per_cycle` from `DES_RPC`), the flow that elaborates and emits it (`rtl`, `rtl-rpc<N>`), and `fw_des_rtl.sv`, a rename onto the wrappers' pins.
- `tests/eq/`: the side-by-side bench (`des_rv_eq_tb.sv`): `fw_des_top` or the lowered `fw_des_rtl` against a reference wrapper or `fw_des_top` (`+lockstep`: pins compared every cycle).

## Running

    ivpm update            # fetch packages/, including the reference (packages/des)
    direnv allow           # IVPM_PACKAGES etc.
    dfm run ref-smoke      # both wrappers against the vectors
    dfm run spl-smoke      # the fw-hdl model against the vectors
    dfm run eq             # the model side by side with each wrapper
    dfm run q1             # the lowered round datapath (tests/q1) against the vectors
    dfm run rtl-eq         # the lowered fw_des (src/rtl) side by side with each wrapper and fw_des_top
    dfm run rtl-eq-opt     # the same, lowered with the optimizer on (rpc1, rpc4)
    dfm run rtl-eq-fixoff  # rpc1 with each Q3 lowering fix switched off in turn
    dfm run smoke          # all of the above but rtl-eq (only rtl-eq-smoke)
    dfm run lint-rtl
    dfm run -j 4 syn-ecp5  # ECP5 synthesis + PnR of the references (syn/results-q0.md)
    dfm run -j 4 syn-q1    # the same for the lowered round datapath (syn/results-q1.md)
    dfm run -j 4 syn-q2    # the same for the lowered fw_des, rounds_per_cycle 0 and 1 (syn/results-q2.md)
    dfm run -j 4 syn-q3    # the same after the Q3 lowering fixes (syn/results-q3.md)
    dfm run -f -j 4 syn-algo        # the whole corpus (rpc0..rpc8, -opt, q1-iter); ~1 h, nearly all rpc0
    dfm run -f -j 4 syn-algo-fixoff # rpc1 with each Q3 fix off
    python3 syn/qor_table.py --step P0 [--fixoff]  # results row for syn/results-algo.md
