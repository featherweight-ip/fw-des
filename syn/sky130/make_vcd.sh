#!/bin/sh
# Power workloads for the D2 rows (gen_pnr.py): the ready/valid smoke bench
# (tests/ref/des_rv_smoke_tb.sv) on each row's routed netlist (6_final.v of the
# -finish task: zero-delay gate-level, so every net is in the VCD), the clock
# at the row's SDC period, every vector both directions one direction at a
# time, no gaps, no backpressure (652 blocks; the same stimulus for every row).
# Writes rundir/sky130-vcd/<row>-u<util>.vcd, DUT scope des_rv_smoke_tb/u_dut.
#
# Cell models: the SkyWater sky130_fd_sc_hd.v (with -DFUNCTIONAL; CELLS= to
# point elsewhere) and syn/sky130/udp_models.v for its UDPs.
#
#   direnv exec . sh syn/sky130/make_vcd.sh [row-uNN ...]   (fw-des root, after the -finish tasks)
# All 12 serially take >10 min; in parallel (~3 min):
#   for n in ref-ao rpc1 ref-po rpc0-pl9-skid; do for u in 30 40 50; do
#     sh syn/sky130/make_vcd.sh $n-u$u & done; done; wait
set -e
root=$(pwd)
out=$root/rundir/sky130-vcd
CELLS=${CELLS:-/home/mballance/projects/psstools/pssc/packages/eqy/examples/spm/sky130_fd_sc_hd.v}
mkdir -p $out
# verilator rejects text after `endif
# (atomic, so several runs, one per row-uNN, can go in parallel)
sed -E 's/^(`endif)[ ]+[A-Za-z_0-9]+.*$/\1/' $CELLS > $out/cells.v.$$
mv $out/cells.v.$$ $out/cells.v
# row  clock-ps  top  half-period(ns)  utils  extra-model(- none)  verilator-flags(- none)
# (D2b memory rows: only u40 exists; their RAM is a module the netlist instantiates, so add its model.
#  The SRAM model has `<= #(DELAY)`: needs --timing.)
while read row clk top half utils model vflags; do
    [ -z "$row" ] && continue
    [ "$model" = - ] && model= || model=$root/$model
    [ "$vflags" = - ] && vflags=
    for u in $(echo $utils | tr , ' '); do
        n=$row-u$u
        [ $# -gt 0 ] && ! echo " $* " | grep -q " $n " && continue
        obj=$out/obj-$n
        rm -rf $obj
        verilator --binary -Wno-fatal -Wno-lint -Wno-style --trace --trace-underscore --timescale-override 1ns/1ps \
            -DFUNCTIONAL +define+UNIT_DELAY= -Mdir $obj --top-module des_rv_smoke_tb \
            +define+DES_RV_DUT=$top +define+DES_TB_HALF=$half "+define+DES_TB_VCD=\"$out/$n.vcd\"" \
            -I$root/rundir/org.fwip.des.des-vectors \
            $vflags $root/src/ref/des_rv_pkg.sv $root/syn/sky130/udp_models.v $out/cells.v $model \
            $root/rundir/org.fwip.des.sky130-$row-p$clk-u$u-finish/results/6_final.v \
            $root/tests/ref/des_rv_smoke_tb.sv > $out/$n.build.log 2>&1
        $obj/Vdes_rv_smoke_tb +grouped +valid_pct=100 +ready_pct=100 > $out/$n.sim.log 2>&1
        echo "$n: $(grep '\[tb\] [0-9]* responses' $out/$n.sim.log) $(grep -c PASS $out/$n.sim.log) PASS"
        rm -rf $obj
    done
done <<EOF
ref-ao 6500 des_ao_rv 3.25 30,40,50 - -
rpc1 6500 fw_des_rtl 3.25 30,40,50 - -
ref-po 5000 des_po_rv 2.5 30,40,50 - -
rpc0-pl9-skid 5000 fw_des_rtl 2.5 30,40,50 - -
ref-po-gff 5000 des_po_rv_gff 2.5 40 rundir/org.fwip.des.sky130-po-ram-gff/ram32x64_1w1r_ff_beh.v -
ref-po-glatch 5000 des_po_rv_glatch 2.5 40 rundir/org.fwip.des.sky130-po-ram-glatch/ram32x64_1w1r_latch_beh.v -
ref-po-sram 5000 des_po_rv_sram 2.5 40 syn/sky130/sram_80x64_sim.v --timing
EOF
