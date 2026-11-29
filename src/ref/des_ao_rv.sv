// freecores des, area-optimized (rtl/verilog/area_opt/des.v, unmodified), on
// ready/valid pins.
//
// The core has no reset, start or done: the caller drives roundSel 0..15, one
// round a cycle, holds desIn/key/decrypt for all 16, and desOut is valid
// (combinationally) in the roundSel == 15 cycle. Its L/R registers load every
// cycle, so the core cannot stall mid-block. This wrapper latches a request,
// runs the 16 rounds and captures the result in a one-entry output register.
// A request is taken only while that register is empty or being emptied, so
// the result always has somewhere to go.
//
// Timing: accept at edge E, rsp_valid after edge E+16, next accept at E+17 at
// the earliest (17 cycles a block).
module des_ao_rv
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
    des_req_t   cur;
    logic       busy;
    logic [3:0] round;
    logic       rsp_valid_q;
    des_rsp_t   rsp_q;
    wire [63:0] des_out;

    assign req_ready = !reset && !busy && (!rsp_valid_q || rsp_ready);
    assign rsp_valid = rsp_valid_q;
    assign rsp       = rsp_q;

    des u_des (
        .desOut   (des_out),
        .desIn    (cur.data),
        .key      (cur.key),
        .decrypt  (cur.decrypt),
        .roundSel (round),
        .clk      (clock));

    always @(posedge clock) begin
        if (reset) begin
            busy        <= 1'b0;
            round       <= 4'd0;
            rsp_valid_q <= 1'b0;
        end else begin
            if (rsp_valid_q && rsp_ready)
                rsp_valid_q <= 1'b0;
            if (!busy) begin
                if (req_valid && req_ready) begin
                    cur   <= req;
                    busy  <= 1'b1;
                    round <= 4'd0;
                end
            end else begin
                if (round == 4'd15) begin
                    rsp_q       <= des_out;
                    rsp_valid_q <= 1'b1;
                    busy        <= 1'b0;
                end
                round <= round + 4'd1;
            end
        end
    end
endmodule
