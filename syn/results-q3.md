# Q3 results: the iterative shape against area_opt (2026-11-29)

Source: `src/spl/fw_des.svh`, unchanged since Q2: get, 16 rounds with a
conditional tick, put. `rounds_per_cycle` = 1 (`src/rtl`'s `rtl-rpc1` view,
set from outside through `fw_param_override`). All the fixes are in the
packages' lowering (zuspec-synth `proc/from_core.py` and `proc/lower.py`; fw-hdl
run-lowering-plan.md §10). Flow as in Q0-Q2: `dfm run -j 4 syn-q3`, yosys
`synth_lattice -family ecp5`, nextpnr-ecp5 LFE5U-85F CABGA381, speed 6 and
8, seeds 1-3. Raw output: `rundir/org.fwip.des.syn-q3/results.{md,json}`.
`syn-q2-rpc1` uses the same view, so it measures the Q3 lowering too; the Q2
rows below are the numbers recorded in [results-q2.md](results-q2.md).

**Since 2026-11-30 (synthesis-algorithms-plan.md A6c) the optimizer is on by
default** (EmitSV `run_optimize` true, 180 s budget): the default rpc1 view
is now q3-rpc1-opt, byte for byte (`rtl-emit-rpc1` and `rtl-emit-rpc1-opt`
emit the same SV). q3-rpc1 below is the lowering with `run_optimize: false`.

| design | what |
|---|---|
| q3-rpc1 | fw_des, `rounds_per_cycle` 1, on the reference pins (`fw_des_rtl`) |
| q3-rpc1-opt | q3-rpc1 with zuspec-synth's netlist optimizer on (`EmitSV run_optimize`); the default since A6c |
| q3-rpc1-inreg | q3-rpc1 with flip-flops on its input pins (`syn/q3_inreg.sv`, measurement only): the pin-to-register paths are timed |
| ref-ao (Q0) | des_ao_rv: area_opt on ready/valid |
| ref-ao-inreg | ref-ao the same way as q3-rpc1-inreg |
| q1-iter (Q1) | `q1_top`: the iterative core hand-written in step(), no handshake |
| q2-rpc1, q2-rpc1-opt (Q2) | the Q2 lowering of the same source |

## Correctness and rate

`dfm run rtl-eq` passes all 18 benches (2652 requests each). The
`rtl-eq-spl-*` benches run in lockstep with fw_des_top on rt-sv, and
0 cycles differ:

| rpc 1 bench | cycles | differing |
|---|---|---|
| random gaps | 46257 | 0 |
| full rate | 45085 | 0 |
| grouped | 46262 | 0 |
| optimizer on | lockstep, passes | 0 |

So the rate is 17.0 cycles a block, as in Q2. `dfm run -j 4 smoke`,
`dfm run q1` and `dfm run eq` pass too.

## Area and Fmax (median of 3 seeds)

| design | LUT4 | FF | CCU2C | Fmax s6 min/med/max (MHz) | Fmax s8 min/med/max | cycles a block | Mblocks/s (s6) | LUT4 x ns a block (s6) |
|---|---|---|---|---|---|---|---|---|
| **q3-rpc1** | **845** | **136** | 3 | 108.4 / **111.3** / 114.2 | 138.6 / **144.6** / 147.1 | 17 | 6.55 | 129 012 |
| q3-rpc1-opt | 761 | 131 | 2 | 110.8 / 118.2 / 118.3 | 149.1 / 155.5 / 156.3 | 17 | 6.95 | 109 421 |
| q3-rpc1-inreg | 855 | 259 | 3 | 109.2 / 109.5 / 111.0 | 134.4 / 139.2 / 140.8 | 17 | 6.44 | 132 690 |
| ref-ao (Q0) | 1033 | 255 | 0 | 112.8 / 115.1 / 115.5 | 146.9 / 149.1 / 149.6 | 17 | 6.77 | 152 517 |
| ref-ao-inreg | 960 | 378 | 0 | 101.9 / 104.0 / 104.3 | 132.4 / 134.1 / 137.8 | 17 | 6.12 | 156 900 |
| q1-iter (Q1) | 864 | 125 | 1 | 105.5 / 110.3 / 113.6 | 143.8 / 144.0 / 150.4 | 17 | 6.49 | 133 205 |
| q2-rpc1 (Q2) | 1423 | 318 | 6 | 75.6 / 75.6 / 78.3 | 99.9 / 100.8 / 100.9 | 17 | 4.45 | 319 974 |
| q2-rpc1-opt (Q2) | 1202 | 314 | 4 | 82.4 / 84.9 / 85.9 | 105.0 / 112.1 / 112.5 | 17 | 4.99 | 240 692 |

Against the §2 iterative row (ref-ao: LUT4 ≤ 1136, Fmax ≥ 103.6 / 134.2
MHz, ≤ 17 cycles a block), **q3-rpc1 meets all four**:

- LUT4 is 845, 0.82× ref-ao's 1033. That is also below q1-iter's 864, the
  hand-shaped step() core, which has no handshake.
- FF is 136, against ref-ao's 255. ref-ao latches the 121-bit request, and
  the lowering doesn't.
- Fmax is 111.3 / 144.6 MHz, 0.97× ref-ao's at both speeds, and above
  q1-iter's.
- The rate is 17.0 cycles a block.
- LUT4 × ns a block is 0.85× ref-ao's.
- With the optimizer on (q3-rpc1-opt), it beats ref-ao on area and on
  Fmax: 761 LUT4, 118.2 / 155.5 MHz.

**The input path, timed (fix 4).** The get's cycle carries round 1, so `req`
feeds the round combinationally. nextpnr doesn't time a pin-to-register path
with no input constraint, so q3-rpc1's Fmax leaves that path out. With the
inputs registered (q3-rpc1-inreg), the Fmax is 109.5 / 139.2 MHz, still above
the target. Its critical path starts at the `req_valid` flop and goes through
the get cycle's source select, the rotate, PC-2 and an S-box into `lr`
(9.0 ns at speed 6). So the pin path is a round plus a select, about as long
as the register path. ref-ao's request latch keeps its pins off the round.
The same wrapper on ref-ao gives 104.0 / 134.1 MHz. Its input flops change
placement, not its logic.

## What each fix did (q3-rpc1's lowering, measured after each step)

Measured with `syn-q2-rpc1-pnr` (the same view) after each change, median of
3 seeds:

| step | LUT4 | FF | Fmax s6 | Fmax s8 |
|---|---|---|---|---|
| Q2 | 1423 | 318 | 75.6 | 100.8 |
| 1a: the index's step ahead of the tick | 1623 | 318 | 84.2 | 110.9 |
| 1b: a table read at `16 - i` folded into a table on `i` | 1935 | 318 | 86.3 | 114.4 |
| 2: no queue on the get port; the put's item read from `lr` | 910 | 132 | 105.5 | 131.3 |
| 3a: the index's start ahead of the get's wait | 831 | 132 | 104.5 | 138.6 |
| 3b: values of the index alone in registers | 799 | 136 | 106.7 | 137.5 |
| 3c: a register holds where its value is never read | 845 | 136 | 111.3 | 144.6 |

1. **The loop index (1a, 1b, 3a, 3b).** Q2's path started with the adders of
   `i + 1` and `16 - (i + 1)`.
   - 1a puts the step ahead of the tick, when the code after the tick
     doesn't read the index. The register then holds the next pass's index.
   - 1b folds a table read whose index comes from a few bits (`SHIFT_T[16 -
     i]`, 5 bits of `i`) into a table on those bits, so no subtract sits
     before the read.
   - 3a moves the constant start `i = 0` ahead of the get's wait. Otherwise
     round 1, in the get's cycle, reads `0` and the other rounds read the
     register, and a mux selects between them.
   - 3b gives each value computed from the index alone, and narrower than
     it, a register of its own. There are four, of 1 bit each: `i == 0`,
     the two shift-is-2 tests and `i == 15`. Each is set where the index is
     set, so the shift amount comes from a flop (Q1's "register the next
     shift").
   - The LUT4 rise at 1a and 1b is ABC9's mapping of the wide-mux cones
     that also fed the 64-bit put item register, not more logic in the RTL.
     It went away with fix 2, which removed that register. The cause was
     not isolated further.
2. **The ports (2).**
   - A get port on pins has no queue. `ready` is the wait flag, and the item
     is taken from the pins in its accept cycle. The queue was always empty
     at an edge.
   - The put's item register is gone too. Its one put's item, traced back
     through the assignments before it (`y = des_fp({lr[31:0], lr[63:32]})`),
     reads only `lr`, which nothing writes while the put waits. So `rsp`
     is FP of `lr`: wires, no register.
   - This cut 121 + 64 FF and their muxes. Timing is unchanged: the 18
     benches pass in lockstep, and data is compared only while valid.
3. **The state muxes (3c).** A private register's next value on a path into
   a wait where it is never read is free, so the lowering holds it.
   - Before, the first edge's `cd = 0` and `lr = 0` (locals starting at
     reset) added an AND term to every bit.
   - Now `cd` is load-or-step (`step ? next : cd`), and `lr` almost is.
     Yosys maps the hold to the flops' clock enable.
   - The put's data pin reads `lr`, which would make `lr` live everywhere.
     The pin is marked as observed only while the put waits
     (`Await.observe`).
4. **The input path** is kept, as it is needed for 17 cycles a block. Its
   timing is measured above.
5. **The optimizer's scaling** is not addressed (below).

## Critical paths (speed 6, best seed)

- **q3-rpc1: 8.75 ns, 9 logic levels.** The path is the state register →
  `S1 && req_valid` (the get cycle's source select: `cd`, `lr` from the
  pins or the registers) → the rotate select → PC-2 (wires) → S-box → `lr`.
  The index and its adders are off the path.
- **q3-rpc1-opt: 8.45 ns.** The same path, from the get's wait flag.
- **q1-iter: 8.8 ns**, from `idx` through the key schedule.
- **ref-ao: 8.66 ns**, from `roundSel` through its 16:1 subkey select.

## What remains

- The get cycle's source select is now the head of the critical path. It is
  the cost of round 1 sharing the get's cycle, which the 17-cycle rate
  needs. Hoisting that select out of the shared round (round 1 on the pins
  and rounds 2-16 on the registers as two datapaths) would double the
  round. Precomputing the state decode buys under one LUT level.
- ABC9's LUT4 count moves ±10% with small RTL changes (1a, 1b, 3b, 3c). The
  §2 area margin (845 against 1136) covers that.
- The optimizer (`run_optimize`) is still off by default. It gives 10% fewer
  LUT4 and 6-7% more Fmax on rpc 1, in 2 s. On rpc 0 it still doesn't finish
  (Q2: over 25 minutes). Fix 5 was not taken up: Q3's focus was rpc 1.
- syn-q2's rows for rpc 0 were not re-measured with the Q3 lowering (its
  ABC9 run takes about 47 minutes). `rtl-eq` covers its correctness.
