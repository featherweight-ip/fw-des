# fw-des

DES ([freecores/des](https://github.com/freecores/des)) written with fw-hdl,
following fw-picorv32: a process-level class model, written against the
canonical fw-hdl API (fw-hdl-spec) and simulated on fw-hdl-rt-sv, on
ready/valid pins, verified side by side against the reference core.

Plan, assessment and status: [des-plan.md](des-plan.md).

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

## Running

    ivpm update            # fetch packages/, including the reference (packages/des)
    direnv allow           # IVPM_PACKAGES etc.
    dfm run ref-smoke      # both wrappers against the vectors
    dfm run spl-smoke      # the fw-hdl model against the vectors
    dfm run smoke          # both
    dfm run lint-rtl
