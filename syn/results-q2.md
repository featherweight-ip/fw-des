# Q2 results: fw_des::run() lowered as written (2026-11-29)

Source: `src/spl/fw_des.svh`, unchanged. `src/rtl` elaborates it under the
lowering top `fw_des_rtl_c` with fw-hdl-fe-sv's `lower` and `lower_run`
(fw-hdl run-lowering-plan.md P0-P5, §8, §9), emits module `fw_des_lowered`,
and renames its pins onto the reference wrappers' (`fw_des_rtl`, wiring
only). `rounds_per_cycle` is set from outside through `fw_param_override`
and folds to a constant. Flow as in Q0 and Q1: `dfm run -j 4 syn-q2`, yosys
`synth_lattice -family ecp5`, nextpnr-ecp5 LFE5U-85F CABGA381, speed 6 and
8, seeds 1-3, on the wrapper's 190 pins (as ref-ao). Raw output:
`rundir/org.fwip.des.syn-q2/results.{md,json}`.

| design | what |
|---|---|
| q2-rpc0 | `rounds_per_cycle` 0 (fw_des's default): get, 16 rounds, put in one cycle; 2 cycles a block |
| q2-rpc1 | `rounds_per_cycle` 1: a tick after every round but the last; 17 cycles a block |
| q2-rpc1-opt | q2-rpc1 with zuspec-synth's netlist optimizer on (`EmitSV run_optimize`) |
| ref-ao (Q0) | des_ao_rv: area_opt on ready/valid |
| q1-iter (Q1) | `q1_top`: the iterative core written in step(), no handshake |

## Correctness and rate

`dfm run rtl-eq`: 18 benches pass. Each has 2652 requests (652
known-answer, 2000 random). They run rounds_per_cycle 0 and 1 against
des_ao_rv, des_po_rv (mixed and grouped) and fw_des_top on rt-sv, and
2, 4 and 8 against des_ao_rv. Against fw_des_top the bench runs
`+lockstep`: both sides get the same gaps and backpressure, and their
pins are compared on every cycle. 0 cycles differ, with random gaps,
grouped, and at full rate. The lowering is the class model edge for edge.

| full rate, 2652 blocks | last response (cycle) | cycles a block |
|---|---|---|
| lowered, rpc 0 | 5305 | 2.0 |
| fw_des_top (rt-sv), rpc 0 | 5305 | 2.0 |
| lowered, rpc 1 | 45085 | 17.0 |
| fw_des_top (rt-sv), rpc 1 | 45085 | 17.0 |
| des_ao_rv | 45086 | 17.0 |
| des_po_rv, grouped | 2686 | 1.0 |

The as-written schedule keeps area_opt's 17 cycles. The get's cycle
carries round 1, and the put's one edge is the 17th cycle
(des-abstraction.md §7).

## Area and Fmax (median of 3 seeds)

| design | LUT4 | FF | CCU2C | Fmax s6 min/med/max (MHz) | Fmax s8 min/med/max | cycles a block | Mblocks/s (s6) | LUT4 x ns a block (s6) |
|---|---|---|---|---|---|---|---|---|
| q2-rpc0 | 11925 | 191 | 0 | 11.5 / 12.2 / 12.3 | 15.2 / 15.2 / 16.2 | 2 | 6.12 | 1 947 376 |
| q2-rpc1 | 1423 | 318 | 6 | 75.6 / 75.6 / 78.3 | 99.9 / 100.8 / 100.9 | 17 | 4.45 | 319 974 |
| q2-rpc1-opt | 1202 | 314 | 4 | 82.4 / 84.9 / 85.9 | 105.0 / 112.1 / 112.5 | 17 | 4.99 | 240 692 |
| ref-ao (Q0) | 1033 | 255 | 0 | 112.8 / 115.1 / 115.5 | 146.9 / 149.1 / 149.6 | 17 | 6.77 | 152 517 |
| q1-iter (Q1) | 864 | 125 | 1 | 105.5 / 110.3 / 113.6 | 143.8 / 144.0 / 150.4 | 17 | 6.49 | 133 205 |

Against the Q0 iterative targets (LUT4 ≤ 1136, Fmax ≥ 103.6 / 134.2 MHz,
≤ 17 cycles a block):

- q2-rpc1 meets the rate, but has 1.38× ref-ao's LUT4 (25% over the
  target) and 0.66× its Fmax.
- q2-rpc1-opt has 1.16× ref-ao's LUT4 and 0.74× its Fmax.
- LUT4 × ns a block is 2.1× ref-ao's for q2-rpc1, 1.6× for q2-rpc1-opt.

Q2's job was to prove the path, not the QoR. The path is proved; Q3 has to
close this gap.

## Critical paths (speed 6, best seed)

- **q2-rpc1: the loop index, then the key schedule, then the round.**
  12.8 ns. The path is `run_i` → a carry chain (`i + 1`) → a carry chain
  (`16 - (i + 1)`, decryption's `SHIFT_T[16 - i]`) → `SHIFT_T` → the `cd`
  rotate select → PC-2 (wires) → S-box → `lr`. q1-iter's path has the
  same shape without the two carry chains: 8.8 ns from `idx` through
  `SHIFT_T` and the rotate select.
  - The two adders are there because the as-written lowering keeps `i++`
    where the source has it, after the tick. A cycle starts with the
    increment, so the register holds the previous round's index, and every
    cycle adds 1 before the table read.
- **q2-rpc1-opt:** the same path, 11.6 ns. One carry chain fewer, and a
  shallower state mux.
- **The input path.** The get shares its cycle with round 1, so the
  request pins feed round 1 combinationally: pin → the queue's 2:1 mux →
  IP and PC-1 (wires) → the key step → the round → `lr`. nextpnr does not
  time unconstrained pin-to-register paths (see Q0's bare-ao note), so the
  Fmax above leaves it out. In a system whose pins are driven from
  registers, it is a round plus a mux. ref-ao latches the request first,
  so it has no such path.
- **q2-rpc0:** 81.3 ns. The path runs from `run_req_qd` (the request) through all 16 rounds and FP into the put's item register (`rsp`), as written. That is about 16 × q1-f's round plus routing. Its LUT4 count (11925, 11.5× ref-ao) is the 16 rounds and key steps unrolled. It has no pipeline registers, which a pipelined shape adds (Q4). Its 191 FF are the queue, `rsp` and the control.

## Why q2-rpc1 is not close to q1-iter

It has 1423 against 864 LUT4, 318 against 125 FF, and 75.6 against 110.3
MHz. The datapath is the same: the same functions, and one round's logic
(the next-state terms of `lr` share one round between the get's cycle and
the loop's). What differs is the lowering's handling around it.

1. **The index increment sits on the critical path**, as above. That
   accounts for about 4 ns of the 12.8. The fix is to move
   `i = i + 1` ahead of the tick when the tick is the body's last wait
   (`from_core._segmented`), or to retime it in the engine. The register
   then holds the next index, as q1-iter's `idx` does, and both carry
   chains go. The same applies to Q1's suggestion to register the next
   shift.
2. **The get port's queue is redundant: 121 FF and a 121-bit 2:1 mux.**
   The request lands in `run_req_qd` and is taken from it in the same
   cycle, because `ready` is high only while a get waits. Its stored value
   is never used. Proving that needs an invariant (`qv` is 0 at every
   cycle's start), which neither proc's optimizer nor yosys finds. A pin
   port can skip the queue (run-lowering-plan.md §9, open).
   - Per register: `req_qd` 121, `lr` 64, `cd` 56, `rsp` (the put's item)
     64, `i` 5, state 2-4, flags 3, `r` 1 (only `decrypt` survives).
   - Without `req_qd`, the 197 FF are what ref-ao's wrapper holds
     (255 FF), less its 121-bit request latch.
3. **Control overhead: per-state next-value muxes.** Every register of
   the process (`cd`, `lr`, the put's item, the index) gets a mux over the
   process's states: the first edge, the get, the loop, the put's wait.
   That is 2-3 levels a bit. q1-iter's step() has one load-or-step mux.
   - The first edge's assignments (locals restarting at reset, D2) add an
     AND term per bit.
   - The put's item register (64 bits) is loaded from the last round's
     combinational result. That is a register q1-iter has no reason to
     have, and ref-ao has as `rsp_q`.
4. **The netlist is unoptimized.** proc's optimizer is off by default.
   Turned on, it gives 221 LUT4 fewer (-16%) and +12% Fmax (84.9 MHz), and
   the result is correct in lockstep (`rtl-eq-spl-rpc1-opt`). It takes 2 s
   on rpc 1. On rpc 0 (the 16 rounds in one netlist) it did not finish in
   25 minutes, so q2-rpc0 has no opt row.

What Q3 should do, in order:

- Register the next index (and the next shift) ahead of the tick: the
  Fmax.
- Drop the get port's queue: 121 FF and about 121 LUT4.
- Merge the per-state muxes: hold rather than recompute, and a load-or-step
  structure for the loop's registers.
- Then compare against the §2 row again. With the first two done, q2-rpc1
  should approach q1-iter plus the handshake.

## Notes

- yosys reads the emitted SV through sv2v, as in Q1.
- The as-written rpc 0 netlist is large: the 16 rounds unrolled into one
  cycle make a 7450-line module. ABC9 alone takes about 47 minutes (yosys took 2840 s in all) on it.
