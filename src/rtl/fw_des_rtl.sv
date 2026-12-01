// The lowered fw_des (fw_des_rtl_pkg.sv, emitted as module fw_des_lowered) on
// the reference wrappers' pins (des_ao_rv, des_po_rv, fw_des_top): a rename
// only. The lowering names a lowered port's pins `<port>_valid`, `_ready` and
// `_data` (fw-hdl run-lowering-plan.md P5, after the crossing convention) and
// the domains' pins `clk`/`rst`; the references name the data pin after the
// port and the domains `clock`/`reset` (des-abstraction.md §7).
module fw_des_rtl
    import des_rv_pkg::*;
(
    input              clock,
    input              reset,

    input  des_req_t   req,
    input              req_valid,
    output             req_ready,

    output des_rsp_t   rsp,
    output             rsp_valid,
    input              rsp_ready
);
    fw_des_lowered u_low (
        .clk             (clock),
        .rst             (reset),
        .u_des_req_valid (req_valid),
        .u_des_req_ready (req_ready),
        .u_des_req_data  (req),
        .u_des_rsp_valid (rsp_valid),
        .u_des_rsp_ready (rsp_ready),
        .u_des_rsp_data  (rsp));
endmodule
