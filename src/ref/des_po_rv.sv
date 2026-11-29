// freecores des, performance-optimized (rtl/verilog/perf_opt/des.v,
// unmodified), on ready/valid pins.
//
// The core is a free-running pipeline with no valid, no stall and no reset: a
// block on desIn/key at edge E is on desOut after edge E+16. Two things make it
// awkward to stream:
//   - It cannot stall, so backpressure on rsp has to be absorbed downstream.
//     A valid bit rides along beside the pipeline (vld[0..16]) and results go
//     into an output FIFO. `outstanding` counts accepted blocks not yet taken
//     on rsp; req_ready drops when it reaches DEPTH, so the FIFO cannot
//     overflow. DEPTH >= 17 sustains one block a cycle.
//   - `decrypt` is not pipelined: key_sel applies it to every stage's subkey at
//     once. The wrapper holds it in `mode` and switches only when no block in
//     stages 0..14 would see the change (a block in stage 15 is captured on
//     desOut at the switching edge, with the old mode). A request in the other
//     direction waits for the pipeline to drain (about 16 cycles).
module des_po_rv
    import des_rv_pkg::*;
#(
    parameter int DEPTH = 32
) (
    input              clock,
    input              reset,

    input  des_req_t   req,
    input              req_valid,
    output             req_ready,

    output des_rsp_t   rsp,
    output             rsp_valid,
    input              rsp_ready
);
    localparam int LAT = 16;                    // edges from desIn to desOut
    localparam int AW  = $clog2(DEPTH);

    logic           mode;
    logic [LAT:0]   vld;                        // vld[k]: block k edges in; vld[LAT]: on desOut
    logic [AW:0]    outstanding;
    des_rsp_t       fifo [DEPTH];
    logic [AW-1:0]  wr_ptr, rd_ptr;
    logic [AW:0]    level;
    wire  [63:0]    des_out;

    wire mode_ok = (req.decrypt == mode) || !(|vld[LAT-2:0]);
    wire fire    = req_valid && req_ready;
    wire pop     = rsp_valid && rsp_ready;

    assign req_ready = !reset && (outstanding < (AW+1)'(DEPTH)) && mode_ok;
    assign rsp_valid = (level != '0);
    assign rsp       = fifo[rd_ptr];

    des u_des (
        .desOut   (des_out),
        .desIn    (req.data),
        .key      (req.key),
        .decrypt  (mode),
        .clk      (clock));

    always @(posedge clock) begin
        if (reset) begin
            mode        <= 1'b0;
            vld         <= '0;
            outstanding <= '0;
            wr_ptr      <= '0;
            rd_ptr      <= '0;
            level       <= '0;
        end else begin
            vld <= {vld[LAT-1:0], fire};
            if (fire)
                mode <= req.decrypt;
            if (vld[LAT]) begin
                fifo[wr_ptr] <= des_out;
                wr_ptr       <= wr_ptr + 1'b1;
            end
            if (pop)
                rd_ptr <= rd_ptr + 1'b1;
            level       <= level + (vld[LAT] ? 1 : 0) - (pop ? 1 : 0);
            outstanding <= outstanding + (fire ? 1 : 0) - (pop ? 1 : 0);
        end
    end
endmodule
