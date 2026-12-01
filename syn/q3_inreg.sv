// Measurement wrappers for ppa-plan Q3 (syn-q3), not for simulation: the
// design's input pins (req, req_valid, rsp_ready) come from flip-flops, so
// nextpnr times the paths that start at them. On its own pins a design's
// pin-to-register paths are not timed (no input constraint), and the
// lowered fw_des feeds the get's cycle, which carries round 1, straight from
// `req` (des-abstraction.md §3.5). Registering the inputs delays them a
// cycle, which breaks the handshake's meaning; only the timing is wanted.
//   q3_inreg_rtl  fw_des_rtl (the lowered fw_des on the reference pins)
//   q3_inreg_ao   des_ao_rv (ref-ao), the same way, for comparison
module q3_inreg_rtl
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
    des_req_t req_q;
    logic     req_valid_q, rsp_ready_q;
    always_ff @(posedge clock) begin
        req_q       <= req;
        req_valid_q <= req_valid;
        rsp_ready_q <= rsp_ready;
    end
    fw_des_rtl u (.clock, .reset, .req(req_q), .req_valid(req_valid_q), .req_ready,
                  .rsp, .rsp_valid, .rsp_ready(rsp_ready_q));
endmodule

module q3_inreg_ao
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
    des_req_t req_q;
    logic     req_valid_q, rsp_ready_q;
    always_ff @(posedge clock) begin
        req_q       <= req;
        req_valid_q <= req_valid;
        rsp_ready_q <= rsp_ready;
    end
    des_ao_rv u (.clock, .reset, .req(req_q), .req_valid(req_valid_q), .req_ready,
                 .rsp, .rsp_valid, .rsp_ready(rsp_ready_q));
endmodule
