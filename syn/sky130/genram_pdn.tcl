# sky130hd PDN for designs with OpenROAD generate_ram macros (orfs.GenerateRam).
# The platform pdn.tcl, plus met4 stripes over each RAM: its VPWR/VGND pins
# are full-width met3 straps (GenerateRam joins the edge stubs), which the
# stripes reach by met3-met4 vias; the core met5 stripes cross the stripes.
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDD$} -power
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPWR}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPB}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSS$} -ground
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VGND}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VNB}
global_connect

set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}

define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {met5}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}

define_pdn_grid -name {ram_grid} -voltage_domains {CORE} -macro -cells {ram.*}
add_pdn_stripe -grid {ram_grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_connect -grid {ram_grid} -layers {met3 met4}
add_pdn_connect -grid {ram_grid} -layers {met4 met5}
