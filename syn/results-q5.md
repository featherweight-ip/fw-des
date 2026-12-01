# Q5: the shape sweep, estimated and placed (DES)

ppa-plan Q5 (synthesis-algorithms-plan D1.4): unroll 1, 2, 4, 8, 16 rounds per
cycle (views rpc1, rpc2, rpc4, rpc8, rpc0), each with its input pins left
untimed (as nextpnr reports a bare design) and registered (the
`syn/q3_inreg.sv` wrapper, measurement only: views `syn-algo-<d>-inreg-pnr`).
Estimates: zuspec-synth `proc/shape.py` `estimate` (ECP5 model ecp5-s6, no
place-and-route). Place-and-route: yosys + nextpnr, ECP5 speed 6, median of
seeds. Optimizer on (default, budget 60 s for the estimate, 180 s in the flow).

Reproduce (fw-des root, through `direnv exec .`):

    python syn/d1_estimate.py --budget 60 --views rpc1,rpc2,rpc4,rpc8,rpc0
    dfm run -f syn-algo-<d>-pnr ; dfm run -f syn-algo-<d>-inreg-pnr   # d = rpc1..rpc8 (~2 min each, parallel)
    dfm run syn-algo-rpc0-inreg-pnr                                    # ~1 h (yosys)
    python syn/q5_picks.py [period_margin]                             # picks under est vs pnr

## The sweep

FF: the inreg wrapper adds 123 flip-flops (req, req_valid, rsp_ready); the
column shows the design's own (pnr FF - 123). Throughput = MHz x blocks/cycle
(Mblocks/s), from the pnr MHz.

| unroll | view | blocks/cycle | LUT4 est / pnr | FF est / pnr | MHz est / pnr (pins untimed) | LUT4 / FF pnr, inreg | MHz est / pnr (inputs registered) | Mblk/s pnr |
|---|---|---|---|---|---|---|---|---|
| 1 | rpc1 | 1/17 | 765 / 805 (0.95x) | 131 / 131 | 137.6 / 106.6 (+29%) | 641 / 131 | 137.6 / 101.3 (+36%) | 6.3 |
| 2 | rpc2 | 1/9 | 1196 / 1488 (0.80x) | 129 / 129 | 98.5 / 72.2 (+36%) | 1230 / 129 | 98.5 / 77.2 (+28%) | 8.0 |
| 4 | rpc4 | 1/5 | 2136 / 2735 (0.78x) | 127 / 127 | 50.5 / 45.5 (+11%) | 2653 / 127 | 53.1 / 46.1 (+15%) | 9.1 |
| 8 | rpc8 | 1/3 | 3820 / 5888 (0.65x) | 126 / 125 | 24.9 / 24.4 (+2%) | 5957 / 125 | 25.5 / 24.0 (+6%) | 8.1 |
| 16 | rpc0 | 1/2 | 6538 / 9542 (0.69x) | 67 / 66 | 292.7 / 293.7 (0%) | 9473 / 66 | 12.0 / 13.1 (-8%) | 146.9 / 6.6 |

References and the pipeline on the same curve (pnr, s6):

| design | LUT4 | FF | MHz | blocks/cycle | Mblk/s |
|---|---|---|---|---|---|
| ref-ao (area_opt) | 1033 | 255 | 115.1 | 1/17 | 6.8 |
| ref-ao-inreg | 960 | 378 | 104.0 | 1/17 | 6.1 |
| ref-po (perf_opt) | 3702 (+32 DPR16X4) | 2029 | 129 | 1 | 129 |
| rpc0-pl9-skid (est 5768 / 2206 / 142.2) | 3848 | 2206 | 144.7 | 1 | 144.7 |

## Where the estimate is right and wrong

- **FF exact** on every row.
- **LUT4 rank order agrees** across the unroll family, both ways. The value is
  low by 0.65-0.95x, more so the wider the unroll (yosys/abc needs more
  LUT4s for the wide round tables than the model's LUT4 trees count). Across
  families it does not: rpc0-pl9-skid is over-estimated 1.5x (5768 vs 3848),
  so the estimate ranks rpc8 below it and pnr ranks it above (5888 vs 3848).
- **MHz rank order agrees** (unroll 1 > 2 > 4 > 8; 16 highest because its
  cycle holds only the output), both ways. The value is optimistic on the
  narrow shapes: +29% rpc1, +36% rpc2, +11% rpc4, ~exact on rpc8, rpc0 and
  the pipeline. With inputs registered the estimate still says equal or
  higher MHz than with pins untimed on rpc4/rpc8 (53.1 vs 50.5, 25.5 vs
  24.9): wrong in direction (registering can only add paths); pnr moves the
  other way only within seed noise (rpc2 is faster registered: 77.2 vs 72.2,
  as LUT4 drops 1488 -> 1230).
- **Registered inputs matter only for rpc0**: the estimate says its get
  cycle carries all 16 rounds from `req` (12 MHz registered vs 293 untimed).
  Place-and-route agrees: 13.1 MHz registered (seeds 12.6-17.5), so the
  estimate is ~8% pessimistic here. Registered, rpc0 gives 6.6 Mblk/s, about
  rpc1's throughput at 15x the LUT4s: the fully unrolled shape only pays off
  when its inputs arrive late in the cycle or are pipelined (rpc0-pl9-skid).

## Do the errors change a pick?

`syn/q5_picks.py`: least pnr-or-est LUT4 meeting (period, rate), over the
five unroll shapes and rpc0-pl9-skid, pins untimed; 86 periods 3-45.5 ns x 6
rates = 516 goals. **32 differ (6%)**:

| rate >= | period (ns) | est picks | pnr picks | why |
|---|---|---|---|---|
| any | 7.0 | rpc0 | rpc0-pl9-skid | pl9-skid est 7.03 ns misses by 0.03 (boundary) |
| 1/17 | 7.5-9.0 | rpc1 | rpc0-pl9-skid | rpc1 period under-estimated (7.27 vs 9.38 ns) |
| 1/9 | 10.5-13.5 | rpc2 | rpc0-pl9-skid | rpc2 period under-estimated (10.2 vs 13.9 ns) |
| 1/5 | 20.0-21.5 | rpc4 | rpc0-pl9-skid | rpc4 period under-estimated (19.8 vs 22.0 ns) |
| 1/3 | 40.5-45.5 | rpc8 | rpc0-pl9-skid | LUT4 rank flip: pl9-skid over-estimated 1.5x |

So yes: two estimator errors change picks, (1) the period of the narrow
rolled shapes (rpc1, rpc2) and (2) LUT4 of the skid pipeline. The ref-ao
goal (8.7 ns, 1/17) lands in band (1): the estimate picks rpc1, which pnr
says misses it (106.6 MHz). The goal path inside the lowering (D1.3) does
not choose among unroll factors (rounds per cycle is an elaboration
parameter), so these picks are made only by `syn/d1_search.py` today.

## Why the estimate is wrong (D1.4.2): known errors, bounded

Not fixed: neither error has a small cause in the model; both are recorded
with their margin.

- **Period, narrow rolled shapes.** The estimate finds the right path:
  nextpnr's critical path on every unroll row starts at `run_req_w`
  (req_ready), goes through the req_valid handshake into the round logic and
  ends at `rsp` (est names `run_lr`, the same depth). It is short by 0-3
  logic levels (est 7 / 10 / 20 / 41, pnr 7 / 13 / 22 / 43 on rpc1/2/4/8):
  the S-box 5- and 6-input functions map to LUT4 -> PFUMX -> L6MUX, and the
  L6MUX input crosses slices (up to 1.37 ns routing). Per-hop routing is
  also above the model's 0.727 ns on short paths (rpc1 0.96, rpc2-8
  0.73-0.77). Bound on this corpus: pnr period / est period 0.98-1.37
  (rpc0, pl9-skid ~1.0; rpc4 1.11; rpc1 1.29; rpc2 1.37).
- **LUT4 across families.** pnr / est is 0.65-0.95 on the unroll family
  (worse the deeper the combinational cone: abc duplicates logic to cut
  depth) and 0.67 on rpc0-pl9-skid (shallow staged cones map tighter). The
  estimator's tally (`syn` probe `rundir/d142_probe.py`) is nearly the same
  for rpc0 (6502) and pl9-skid (5768): 2:1 and 6-input `ite` trees and
  4-input xors, i.e. the same logic; place-and-route gives 9542 vs 3848.
  The model has no term for cone depth, so it cannot rank the pipeline
  against the unrolled shapes. Bound: pnr / est LUT4 0.65-1.54.
- **A uniform period margin does not help**: `python syn/q5_picks.py M`
  gives 32 differing goals at M=1.0, 31 at 1.15, 49 at 1.3, 62 at 1.37
  (a margin moves the error to rpc0 at 3.5-9 ns). With rpc1/rpc2 at their
  pnr MHz, 21 differ (the rest is the rpc8 / pl9-skid LUT4 rank flip and the
  7.0 ns boundary). So: the search's picks are to be trusted within a family
  (unroll factor, or pipeline cut); between families, or when two shapes'
  LUT4 are within 1.5x or a period within 1.37x of the goal, place both.
- Practical reach: the goal path inside the lowering (D1.3) picks only
  among loop shapes of one source, not unroll factors, so these errors
  affect `syn/d1_search.py` picks, not flow runs.

## rpc1 is slower than recorded

The default rpc1 SV (rtl-emit-rpc1 == rtl-emit-rpc1-opt, same md5) now
places at 805 LUT4 / 106.6 MHz s6; results-algo.md recorded rpc1-opt at
811 / 117.3, and ppa-plan Q3 761 / 118.2. Re-running syn-algo-rpc1-opt-pnr
gives 805 / 106.6 too, so it is the SV, not seed noise. Some change after
those rows slowed rpc1 below ref-ao's 115.1 MHz (the Q3 target). Found in
Q6 ([results-q6.md](results-q6.md)): retiring fix 3c (G1); with 3c on, 722 / 119.5.

## As-written rate

The as-written shape's blocks/cycle is unknown on DES (handshake wait loops:
run_lower `_cycles` returns None), so goals with a rate exclude it. Measuring
it needs a netlist simulation that drives the handshakes. Open.
