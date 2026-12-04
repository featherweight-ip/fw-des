// ref-po (src/ref/des_po_rv.sv) with its 32 x 64 output FIFO in a memory block
// instead of flip-flops: the sky130 rungs of D2b (sky130-plan.md). The control
// is des_po_rv's, line for line; only `fifo[]` moves out to a memory port:
//   des_po_rv_gff     OpenROAD generate_ram, flip-flop storage (ram32x64_1w1r_ff)
//   des_po_rv_glatch  OpenROAD generate_ram, latch storage (ram32x64_1w1r_latch)
//   des_po_rv_sram    OpenRAM macro sky130_sram_1rw1r_80x64_8 (64 x 80: half the
//                     words and 16 of 80 bits unused; the smallest that fits)
// generate_ram reads asynchronously (addr_r0 -> Q), so it drops in for the
// array. The OpenRAM macro registers its read address at the clock edge, so
// the read address is the *next* rd_ptr, and a word written at the same edge
// it is read comes from a bypass register instead.
module des_po_rv_mem
    import des_rv_pkg::*;
#(
    parameter int DEPTH     = 32,
    parameter bit SYNC_READ = 0
) (
    input              clock,
    input              reset,

    input  des_req_t   req,
    input              req_valid,
    output             req_ready,

    output des_rsp_t   rsp,
    output             rsp_valid,
    input              rsp_ready,

    // FIFO storage: write port, and a read port (async: data for mem_raddr;
    // SYNC_READ: data for the mem_raddr of the previous edge)
    output             mem_we,
    output [$clog2(DEPTH)-1:0] mem_waddr,
    output [63:0]      mem_wdata,
    output [$clog2(DEPTH)-1:0] mem_raddr,
    input  [63:0]      mem_rdata
);
    localparam int LAT = 16;                    // edges from desIn to desOut
    localparam int AW  = $clog2(DEPTH);

    logic           mode;
    logic [LAT:0]   vld;                        // vld[k]: block k edges in; vld[LAT]: on desOut
    logic [AW:0]    outstanding;
    logic [AW-1:0]  wr_ptr, rd_ptr;
    logic [AW:0]    level;
    wire  [63:0]    des_out;

    wire mode_ok = (req.decrypt == mode) || !(|vld[LAT-2:0]);
    wire fire    = req_valid && req_ready;
    wire pop     = rsp_valid && rsp_ready;

    assign req_ready = !reset && (outstanding < (AW+1)'(DEPTH)) && mode_ok;
    assign rsp_valid = (level != '0);

    assign mem_we    = vld[LAT];
    assign mem_waddr = wr_ptr;
    assign mem_wdata = des_out;

    generate if (SYNC_READ) begin : g_sync
        logic          byp;
        logic [63:0]   byp_data;
        assign mem_raddr = rd_ptr + AW'(pop);
        always @(posedge clock) begin
            byp      <= mem_we && (mem_waddr == mem_raddr);
            byp_data <= des_out;
        end
        assign rsp = byp ? byp_data : mem_rdata;
    end else begin : g_async
        assign mem_raddr = rd_ptr;
        assign rsp       = mem_rdata;
    end endgenerate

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
            if (vld[LAT])
                wr_ptr <= wr_ptr + 1'b1;
            if (pop)
                rd_ptr <= rd_ptr + 1'b1;
            level       <= level + (vld[LAT] ? 1 : 0) - (pop ? 1 : 0);
            outstanding <= outstanding + (fire ? 1 : 0) - (pop ? 1 : 0);
        end
    end
endmodule

`define DES_PO_RV_MEM_PORTS \
    input clock, input reset, \
    input des_rv_pkg::des_req_t req, input req_valid, output req_ready, \
    output des_rv_pkg::des_rsp_t rsp, output rsp_valid, input rsp_ready

`define DES_PO_RV_MEM_CTL(sync) \
    wire we; wire [4:0] waddr, raddr; wire [63:0] wdata, rdata; \
    des_po_rv_mem #(.DEPTH(32), .SYNC_READ(sync)) u_ctl ( \
        .clock, .reset, .req, .req_valid, .req_ready, .rsp, .rsp_valid, .rsp_ready, \
        .mem_we(we), .mem_waddr(waddr), .mem_wdata(wdata), .mem_raddr(raddr), .mem_rdata(rdata));

module des_po_rv_gff (`DES_PO_RV_MEM_PORTS);
    `DES_PO_RV_MEM_CTL(0)
    ram32x64_1w1r_ff u_fifo (
        .clk(clock), .D(wdata), .Q(rdata), .addr_w(waddr), .addr_r0(raddr), .we(we));
endmodule

module des_po_rv_glatch (`DES_PO_RV_MEM_PORTS);
    `DES_PO_RV_MEM_CTL(0)
    ram32x64_1w1r_latch u_fifo (
        .clk(clock), .D(wdata), .Q(rdata), .addr_w(waddr), .addr_r0(raddr), .we(we));
endmodule

module des_po_rv_sram (`DES_PO_RV_MEM_PORTS);
    `DES_PO_RV_MEM_CTL(1)
    wire [79:0] unused_dout0, dout1;
    sky130_sram_1rw1r_80x64_8 u_fifo (
        .clk0(clock), .csb0(~we), .web0(1'b0), .wmask0(10'h0ff),
        .addr0({1'b0, waddr}), .din0({16'b0, wdata}), .dout0(unused_dout0),
        .clk1(clock), .csb1(1'b0), .addr1({1'b0, raddr}), .dout1(dout1));
    assign rdata = dout1[63:0];
endmodule
