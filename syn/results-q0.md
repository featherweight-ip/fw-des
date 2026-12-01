# Q0 results: ECP5 baseline of the references (2026-11-29)

Flow: `dfm run -j 4 syn-ecp5` (`syn/flow.yaml`, about 80 s). yosys
`synth_lattice -family ecp5`, then nextpnr-ecp5 on LFE5U-85F CABGA381,
`--freq 100`, speed 6 and 8, seeds 1-3. Each design on its own pins, no
wrapper (190 pins). Raw output: `rundir/org.fwip.des.syn-ecp5/results.{md,json}`.
Rates are at the median Fmax; cycles a block are the wrappers' full-rate
rates, measured in `spl-eq-ao-rpc1` and `ref-po-stream`.

## Area and Fmax

| design | LUT4 | FF | CCU2C | DPR16X4 | DP16KD | Fmax s6 min/med/max (MHz) | Fmax s8 min/med/max |
|---|---|---|---|---|---|---|---|
| ref-ao (des_ao_rv) | 1033 | 255 | 0 | 0 | 0 | 112.8 / 115.1 / 115.5 | 146.9 / 149.1 / 149.6 |
| ref-po (des_po_rv, FIFO in LUT RAM) | 3702 | 2029 | 12 | 32 | 0 | 104.1 / 128.6 / 141.0 | 171.1 / 175.2 / 180.9 |
| ref-po-ff (FIFO in flip-flops) | 5366 | 4077 | 12 | 0 | 0 | 134.9 / 143.1 / 148.1 | 177.6 / 187.3 / 193.6 |
| bare-ao (area_opt `des`) | 1038 | 64 | 0 | 0 | 0 | 142.1 / 144.8 / 163.7 | 177.1 / 188.1 / 195.7 |
| bare-po (perf_opt `des`) | 3519 | 1984 | 0 | 0 | 0 | 156.6 / 168.7 / 169.0 | 202.8 / 217.7 / 218.7 |

## Rate and area x time (speed 6, median Fmax)

| design | cycles a block | Mblocks/s | LUT4 x ns a block |
|---|---|---|---|
| ref-ao | 17 | 6.77 | 152 517 |
| ref-po | 1 | 128.6 | 28 790 |
| ref-po-ff | 1 | 143.1 | 37 503 |
| bare-ao | 16 | 9.05 | 114 711 |
| bare-po | 1 | 168.7 | 20 854 |

## What the critical paths say

- **ref-ao: the subkey select.** The path runs from the wrapper's `round`
  register through area_opt's `key_sel` (each subkey bit picked from 16
  round positions by `roundSel`), an S-box and the round XOR into `R`:
  8.66 ns at speed 6. This is the mux that des-abstraction.md §3.3 says the
  rotating `cd` register replaces with about a 5:1 mux, so the iterative
  fw shape can gain on Fmax as well as on LUTs.
- **bare-ao is not a true floor for Fmax.** Its `roundSel` and `key` are
  pins, and nextpnr does not time unconstrained pin-to-register paths, so
  the key select drops out of its timed paths (6.11 ns, register to
  register through one round). Its area is the floor. Its 64 flip-flops
  hold only L and R: the key has to be held on the pins for the 16 cycles.
- **ref-po: the wrapper's counter.** The path is `level` -> `rsp_valid` ->
  `rsp_ready` -> the `outstanding` adder (CCU2C carry chain), not the DES
  rounds: 7.09 ns, with a wide spread over seeds (104-141 MHz). perf_opt's
  own path is one round (5.9 ns, bare-po). A fw pipeline with a stall
  policy has its own control path. This is the one to beat.
- **ref-po's FIFO** maps to 32 DPR16X4 (32 x 64 bits). In flip-flops it
  costs about 2050 FF and 1660 LUT4 more. Its Fmax is higher and spreads
  less over seeds; why is not yet looked at.

## Targets that follow (ppa-plan.md §2, owner to confirm)

| shape | against | LUT4 | Fmax s6 / s8 | rate |
|---|---|---|---|---|
| iterative | ref-ao | <= 1136 | >= 103.6 / 134.2 MHz | <= 17 cycles a block |
| pipelined | ref-po | LUT4 + FF <= 6304 (+ RAM as ref-po) | >= 115.7 / 157.7 MHz | 1 a cycle |
| pipelined, FIFO-free fw | ref-po-ff | LUT4 + FF <= 10387 | >= 128.8 / 168.6 MHz | 1 a cycle |

## Notes

- yosys's own SV reader refuses `import` in a module header
  (`des_ao_rv`, `des_po_rv`); the Synth task falls back to sv2v and says so.
- The side-by-side benches (`dfm run eq`) pass: 2652 requests (652
  known-answer, 2000 random), fw_des_top against each wrapper. With
  `rounds_per_cycle = 1` at full rate, fw_des_top's last response is at
  cycle 45085 and des_ao_rv's at 45086: 17.0 cycles a block each. With the
  default shape on rt-sv, fw_des_top streams one block every 2 cycles
  (5305 cycles for 2652 blocks, grouped), because std's rv endpoints take
  a cycle for each await. That is rt-sv's timing, not a lowering result.
