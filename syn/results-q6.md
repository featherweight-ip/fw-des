# Q6: shapes derived from the reference goals (DES)

ppa-plan Q6 (synthesis-algorithms-plan D1.5): give the shape search each
reference design's goal (clock period, blocks per cycle) and check that it
picks a shape at or below the reference on the curve; place the picks.
Place-and-route: yosys + nextpnr, ECP5 speed 6, median of 3 seeds. LUT4 and
FF are nextpnr's "Total LUT4s" / "Total DFFs" for every row (ref-po's
3918 LUT4 include its 32 DPR16X4 RAMs; the Q5 table's 3702 is yosys' count
without them).

Reproduce (fw-des root, through `direnv exec .`):

    python syn/d1_search.py --budget 60 --period 8.7  --rate 0.0588   # ref-ao goal
    python syn/d1_search.py --budget 60 --period 7.75 --rate 1        # ref-po goal
    dfm run -f syn-algo-rpc1-pnr ; dfm run -f syn-algo-rpc0-pl9-skid-pnr
    dfm run -f -D rtl-emit-rpc1.run_q3_fix_on=3c syn-algo-rpc1-pnr    # rpc1 with fix 3c
    rundir/d15_knob.sh <label> [VAR=val..] [-- dfm args]               # rpc1 pnr per knob -> rundir/d15_knobs.txt

## Picks

| goal | reference (LUT4 / FF / MHz) | pick (estimate) | pick placed | verdict |
|---|---|---|---|---|
| ref-ao: 8.7 ns, 1/17, 3c off (G1 to D1.5.2) | 1033 / 255 / 115.1 | rpc1 (765 / 131 / 137.6) | 811 / 131 / 106.6 (104.3-112.2) | **misses period** (area -21%) |
| ref-ao, fix 3c on (default since D1.5.2) | 1033 / 255 / 115.1 | rpc1 | 722 / 131 / 119.5 (113.3-120.6) | **met**: -30% LUT4, +4% MHz |
| ref-po: 7.75 ns, 1/cycle | 3918 / 2029 / 129 | rpc0-pl9-skid (5768 / 2206 / 142.2) | 3848 / 2206 / 144.7 (136.7-151.6) | **met** on LUT4 (-2%) and MHz (+12%); FF +9% |

## ref-po: the cut

Other cut periods of the skid pipeline (`-D rtl-emit-rpc0-pl9-skid.timing_period_ns=N`):

| cut ns | LUT4 | FF | MHz s6 (3 seeds) |
|---|---|---|---|
| 7, 8, 9 | 3848 | 2206 | 144.7 / 151.6 / 136.7 (same SV) |
| 10 | 3999 | 1962 | 97.7 / 95.3 / 97.3 |
| 11, 12 | 3977 | 1230 | 88.4 / 94.5 / 91.9 |

Coarser cuts save flip-flops but not LUT4, and miss 7.75 ns. 9 ns is the
pick; no cut is below ref-po on all three of LUT4, FF and period.

## ref-ao: why rpc1 is slower than recorded

rpc1 placed at 811 / 117.3 MHz at A5a and now places at 106.6 MHz. Runs of
`syn-algo-rpc1-pnr` are deterministic (same SV, same numbers). Turning each
optimizer pass off (rundir/d15_knobs.txt):

| change | LUT4 | MHz s6 median |
|---|---|---|
| default | 811 | 106.6 |
| ZSP_PROTOCOL / PROVENANCE / HOLD_UNREAD / PERMFOLD = 0 | 811 | 106.6 (same SV) |
| ZSP_SIMPLIFY=0 | 893 | 109.4 |
| ZSP_NARROW=0 | 666 | 105.4 |
| ZSP_MERGE_ARMS=0 | 947 | 106.3 |
| ZSP_MERGE_SHARE=0 | 744 | 105.6 |
| optimizer off | 1021 | 111.9 |
| retired fix 1a, 1b or 3a on | 811 | 106.6 (same SV) |
| **retired fix 3c on** | **722** | **119.5** |

The slowdown is G1's retiring of fix 3c ("a register holds where its value
is never read"). With 3c, `run_cd`'s next value is one load enable
(`run_t6 = run_t2 & ~run_i_sh3`) around a mux on state bits only. Without
it, each of the 8 shifted bits per round has a priority chain of four arm
guards, each an AND of handshake and state terms, ending in hold: more
levels on the req_valid -> rounds path. The pass meant to replace 3c,
`hold_unread` (opt/arms.py), changes the netlist (1772 -> 1837 nodes) but
the emitted SV is byte-identical with it off: later passes (merge_arms,
seqcorr) undo or ignore its don't-care loads. The A5a "Golden 3c" result
(rpc1-no3c-opt 752 LUT4, Fmax -7.5% vs the fix, "within seed band") hid
this; same-run, same-seed rows show the cost is 11%.

### D1.5.2: arm liveness in hold_unread

`read_states` now follows each arm of a next value to the states that arm can
reach (solver), and `hold_unread` turns arms that only lead to unread states
into holds (zuspec-synth opt/arms.py `_arm_reads`, `_hold_dead_arms`;
`ZSP_ARM_LIVE=0` / `ZSP_HOLD_PRUNE=0` give the old behaviour). run_cd's next
value is now `run_t5 ? (mux on state bits) : hold`, fix 3c's shape.

| change | LUT4 | MHz s6 (3 seeds) | median |
|---|---|---|---|
| arm liveness (new default) | 653 | 106.4 113.1 106.7 | 106.7 |
| arm liveness + fix 3c on | 803 | 118.0 116.2 118.6 | 118.0 |
| new default, ZSP_HOLD_PRUNE=0 | 794 | 106.7 110.0 112.2 | 110.0 |
| new default, ZSP_NARROW=0 | 876 | 102.8 102.9 105.2 | 102.9 |
| new default, ZSP_SIMPLIFY=0 | 876 | 107.5 107.0 106.7 | 107.0 |
| new default, ZSP_MERGE_SHARE=0 | 819 | 106.6 113.9 110.9 | 110.9 |
| new default, ZSP_PROTOCOL / PROVENANCE=0 | 653 | same SV | 106.7 |

Area: -20% (811 -> 653). Fmax: no gain. The default and 3c SVs now have the
same datapath (`run_lr` / `run_cd` next values and their enables are the same
terms); they differ only in control: without 3c `rsp_valid` is `run_i[4]`
(5-bit `run_i`, no `run_rsp_qv` register), `run_i_sh3 <= (run_i==14 & run_t4)
& ~run_i_sh3` (3c: `run_t6 ? (14==run_i) : run_t5`), and `run_req_w`'s next
value is a 4-term OR of handshake terms (3c: `(run_req_w & ~req_valid) |
run_t4 | state==0`). The critical path (seed 1, 9.4 ns) is run_req_w (the
req_ready pad) -> one LUT on run_i_sh3/req_valid -> 4 LUTs + a PFUMX/L6MUX of
the round -> run_lr; ~60% routing. No optimizer knob reaches 115.1 MHz.

Separate rsp-valid register (step 145): without 3c the lowering does emit a
`run_rsp_qv` register (rtl-emit-rpc1-no3c, optimizer off); seqcorr proves it
equal to `run_i[4]` and keeps the lower AIG node (`run_i[4]`) as the class
representative. A temporary switch keeping 1-bit registers out of merges into
wider ones gave `rsp_valid = run_rsp_qv` again, but 796 LUT4 / s6 107.12
105.55 112.33 (median 107.1): no Fmax gain, so the fold is not the cause.
Reverted. The ref-ao goal (115.1 MHz) is met only with fix 3c on (803 / 118.0).

### D1.5.2 outcome: fix 3c back on by default (owner, 2026-12-01)

The owner chose to turn fix 3c back on by default
(zuspec-synth `from_core.Q3_FIXES_DEFAULT = {2, 3b, 3c}`). With 3c on, the
two D1.5.2 passes (arm liveness in `read_states`, dead-arm pruning in
`hold_unread`) made rpc1 larger and slower, so they are now off by default
(`$ZSP_ARM_LIVE=1` / `$ZSP_HOLD_PRUNE=1` turn them on). Fix 3c on, place and
route (s6 per seed, median; rows `d152_*` in rundir/d15_knobs.txt):

| design | arm passes on (LUT4 / MHz) | prune off only | both off (**default**) |
|---|---|---|---|
| rpc1 | 862 / 116.0 112.8 110.4 (112.8) | 803 / 116.2 | **722 / 120.6 119.5 113.3 (119.5)** |
| rpc2 | 1317 / 74.4 | 1396 / 75.9 | 1384 / 73.1 |
| rpc4 | 2695 / 42.4 | 2691 / 45.9 | 2691 / 45.9 |
| rpc8 | 4599 / 24.2 | 4599 / 24.2 | 4599 / 24.2 |

rpc1 default is now SV cff5cfab, the same as before D1.5.2 with 3c on:
**ref-ao goal met** (722 / 131 / 119.5 vs 1033 / 255 / 115.1: -30% LUT4,
+4% MHz). rpc2 loses 5% LUT4 / 2% MHz without the passes, rpc4 gains 8% MHz.
Gates: rtl-eq, rtl-eq-fixoff, rtl-eq-opt pass; process fuzz 804 pass;
opt_golden re-made (old: rundir/z1d_golden.pre-d152-3c.json), --check 0 differ.
