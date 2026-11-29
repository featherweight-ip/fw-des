# Reference: freecores/des

- Source: https://github.com/freecores/des, fetched by ivpm into `packages/des`
  (`ivpm.yaml`, dep set `dev`). It is pinned to commit
  `6f7865564a0cad10868ccd1d9988043c938fec6b` (2022-10-30) because the repo has no tags.
- Author: Rudolf Usselmann (area_opt `key_sel.v`: Sakamoto Yasuhiro, 2004).
  The license is in each file's header (BSD-style).

None of its source is copied into this repo. The flow derives what it needs
at build time:

| Task | Script | Output (task rundir) |
|---|---|---|
| `des-ao-core`, `des-po-core` (src/ref/flow.yaml) | `gen_sim.py` | sbox1..8, crp, and the variant's key_sel/des, rewritten as below |
| `des-vectors` (tests/vectors/flow.yaml) | `tests/vectors/gen_vectors.py` | `des_vectors.svh`: the 326 vectors of `bench/verilog/des_test_ao.v` |

## The rewrites in `gen_sim.py`

Both are mechanical and keep the synthesized meaning:

| Rewrite | Why |
|---|---|
| `always @(a or b ...)` → `always @(*)` (sboxes, `key_selh`, des3 muxes) | With `--timing`, Verilator takes the list as a plain event control. An sbox whose address never leaves its power-up value is never evaluated and drives 0, so the first blocks through perf_opt come out wrong (iverilog is right because it sees X→0). |
| `x <= #1 y` → `x <= y` | The delays carry no meaning, and each one costs Verilator a coroutine. |

## Upstream bugs found

- **area_opt does not elaborate as shipped.** `area_opt/des.v` instantiates
  `key_sel`, but `area_opt/key_sel.v` (the Sakamoto rewrite) defines
  `key_selh`. Upstream's `des_test_ao` FuseSoC target builds the perf_opt
  files, so CI never exercised area_opt. `des_ao_key_sel.v` (ours) supplies a
  `key_sel` shim over `key_selh`.
