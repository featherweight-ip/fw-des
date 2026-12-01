# Q1 results: the round datapath through step()/comb() lowering (2026-11-29)

Source: `tests/q1/sv/des_q1_pkg.sv`, test-only components written with
the same `fw_des_spl_pkg` functions that `fw_des::run()` uses
(`des_ks_step`, `des_pc2`, `des_round`, `des_ip`, `des_fp`, `des_pc1`).
They are lowered by fe-sv (`Elaborate`, `EmitSV`), checked by `dfm run q1`
and measured by `dfm run -j 4 syn-q1`. The flow is as in Q0: ECP5
LFE5U-85F, speed 6 and 8, seeds 1-3. Raw output is in
`rundir/org.fwip.des.syn-q1/results.{md,json}` and each design's
`syn-*-synth/stat.json`.

| design | what |
|---|---|
| q1-perm | `des_q1_perm`, comb: IP, FP, PC-1 and PC-2 alone |
| q1-f | `des_q1_f`, comb: `des_round` (E, the subkey XOR, the S-boxes, P, the XOR with L) |
| ref-f | freecores' `crp` and the XOR with L (`tests/q1/ref/des_q1_ref_f.v`) |
| q1-round | `des_q1_round`, step: one round a cycle on `lr` and `cd`, with a round counter and `decrypt`; load takes IP(block) and PC-1(key) |
| q1-iter | `q1_top`: a full iterative DES. perm's IP and PC-1 feed q1-round and perm's FP takes its output. 16 cycles plus the load |

`dfm run q1` runs q1-iter on all 326 known-answer vectors in both
directions: 652 blocks, 0 errors.

## Do the permutations fold?

Yes. q1-perm synthesizes to **0 cells**: IP, FP, PC-1 and PC-2 are loops
over `localparam` tables, emitted as SV `for` loops in `function
automatic` and unrolled by yosys. They come out as wiring. ppa-plan §3.1
is settled for SV emission.

## Area

| design | LUT4 | PFUMX | L6MUX21 | FF | CCU2C | generic 4-LUTs (`synth -lut 4`) |
|---|---|---|---|---|---|---|
| q1-perm | 0 | 0 | 0 | 0 | 0 | 0 |
| q1-f | 226 | 58 | 16 | 0 | 0 | 345 |
| ref-f | 261 | 64 | 16 | 0 | 0 | 339 |
| q1-round | 554 | 121 | 49 | 125 | 1 | 674 |
| q1-iter | 864 | 281 | 116 | 125 | 1 | 682 |
| bare-ao (Q0) | 1038 | 258 | 155 | 64 | 0 | 898 |

- **The S-boxes map like the reference's.** On ECP5, q1-f has 35 fewer
  LUT4 than ref-f. On generic 4-LUTs the two are within 2% (345 and 339).
  The table reads `SBOX_T[{3'(b), six[5], six[0], six[4:1]}]` reach the
  same 6-input functions as freecores' `case`. They do not lower as a
  512-way mux (§3.2).
- **The iterative core is smaller than area_opt's.** q1-iter has 864
  LUT4, against 1038 for bare-ao and 1033 for ref-ao. It is below the
  Q0 target (≤ 1136). It has 61 more FF than bare-ao: the 56-bit `cd`
  register, `decrypt` and the 4-bit round counter. bare-ao has no key
  register: its key has to be held on the pins for 16 cycles, and ref-ao
  (255 FF) adds the wrapper's registers. On generic 4-LUTs it is 682
  against 898 (-24%). This is the rotating `cd` against area_opt's 16:1
  `key_sel` (§3.3).
- **ECP5 wide-LUT mapping is sensitive to flattening.** q1-round is the
  same module that q1-iter instantiates, but it maps to 554 LUT4 alone
  and 864 inside the flattened `q1_top`. `q1_top` with `-noflatten` is
  554. Flattened first and then synthesized, it is 659. The generic
  4-LUT counts (674 and 682) show the logic is the same. The headline
  number is the flow's default (864); 554 is what the same logic can
  map to. The cause has not been investigated.

## Fmax (median of 3 seeds, MHz)

| design | speed 6 | speed 8 | cycles a block | Mblocks/s (s6) | LUT4 x ns a block (s6) |
|---|---|---|---|---|---|
| q1-round | 118.7 (116.9-125.3) | 152.2 (149.3-154.7) | 17 | 6.98 | 79 356 |
| q1-iter | 110.3 (105.5-113.6) | 144.0 (143.8-150.4) | 17 | 6.49 | 133 205 |
| ref-ao (Q0) | 115.1 | 149.1 | 17 | 6.77 | 152 517 |

- q1-iter meets the Q0 target (≥ 103.6 / 134.2) and is 4% below ref-ao
  (3% at speed 8). Its LUT4 × ns a block is 13% better than ref-ao's. The
  Mblocks/s is lower for now because the rate is the same (17 cycles) and
  Fmax is a little lower.
- **The critical path is the key schedule, in series with the round.**
  The path is the round counter `idx` → `SHIFT_T[idx]` (and the
  direction) → the `cd` rotate select → PC-2 (wires) → S-box → `lr`.
  That is 8.8 ns at speed 6. `des_ks_step` computes this cycle's rotation
  from `idx` in the same cycle that uses it. ref-ao's path has the same
  shape (round register → 16:1 `key_sel` → S-box). The fix is in the
  shape, not the lowering: register the next round's shift (2 bits) one
  cycle ahead, so the rotate select reads a register. Q3 should try it.

## What the lowering needed (packages)

- **zuspec-fe-sv** (run-lowering P1 and Q1):
  - `StmtMapper._map_for_loop` maps a counted SV `for` to `StmtFor` over
    `range(a, stop, k)`. It replaces the old placeholder, which dropped
    the bounds. Any other loop form is an error.
  - `ExprMapper` maps concatenation, replication and part selects
    (`[h:l]`, `[b +: w]`, `[b -: w]`), and sized literals keep their
    width. A scalar `parameter` becomes its value and a table becomes
    `ExprRefParam`.
  - `ProcMapper` collects the package functions a block calls,
    transitively (`funcs`), and the tables they read (`consts`). It sets
    the expression mapper's `type_fn`, so casts such as `3'(b)` are kept
    in process blocks. Before, casts were silently dropped.
  - Tests: `tests/unit/test_proc_for.py`, covering `for` in `step()` and
    in `run()`, a rejected form, and package functions and tables.
- **zuspec-ir-core**: `DataTypeComponent.proc_funcs` and `proc_consts`,
  and `ProcConst`.
- **fw-hdl-fe-sv** (`ir_map.py`): sets `proc_funcs` and `proc_consts`
  from the ProcMapper. One e2e expectation is updated, because a sized
  literal now prints sized (`2'd1`).
- **zuspec-be-sv** (`proc_emit.py`): tables become `localparam` arrays,
  package functions become `function automatic`, `range()` loops become
  `for`, plus `return`, concatenation, replication, part select and calls
  of those functions. Test: `test_proc_funcs` and its Verilator lint.

The emitted SV leaves the unrolling to the synthesis tool. That is enough
for the SV path. An engine that reads the IR (proc, run-lowering P2) still
has to inline and unroll these functions itself.

## Notes

- Verilator warns `WIDTHEXPAND` at `des_ks_step(cd, idx, dec)`: the 4-bit
  `idx` meets the `int i` argument, and the emitter drops the implicit
  conversion, which SV puts back. The warning is harmless.
- yosys's SV reader refuses the emitted `localparam ... [0:N]` tables, so
  the Synth task reads them through sv2v, as for the references.
- q1-perm has 408 pins and q1-f and ref-f have no clocked paths, so all
  three are synthesis only (no place and route).
