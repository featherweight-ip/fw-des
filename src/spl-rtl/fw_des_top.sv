// fw_des on the same ready/valid pins as the reference wrappers (des_ao_rv,
// des_po_rv). Benches swap it in for either wrapper unchanged.
//
// The class side runs on fw-hdl-rt-sv: fw_des_top_c puts `req` through std's
// fw_rv_get_ep (ready only while fw_des waits in get) and `rsp` through
// std's fw_rv_initiator. fw_pin_bridge joins each class signal to a module
// pin, and the clock pin drives the class clock domain. Simulation only: the
// module calls rt-sv's internal elaborate entry, as fw-hdl's wb_xtor mixed
// bench does, since rt-sv has no public one yet. One instance per simulation
// (it is rt-sv's root, "top").
`include "fw_hdl_macros.svh"

package fw_des_top_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import des_rv_pkg::*;
    import fw_des_spl_pkg::*;

    class fw_des_top_c extends fw_component;
        `fw_component_utils(fw_des_top_c)

        fw_clock_domain                     clk;
        fw_reset_domain                     rst;
        fw_input #(bit)                     reset;
        fw_mirror #(fw_rv_if #(des_req_t))  req;
        fw_bundle #(fw_rv_if #(des_rsp_t))  rsp;

        fw_rv_get_ep #(des_req_t)           u_req;
        fw_rv_initiator #(des_rsp_t)        u_rsp;
        fw_des                              u_des;

        virtual function void build();
            int rpc;
            // The period is unused: the clock pin's bridge drives the domain.
            clk   = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst   = fw_reset_domain::create("rst", this,
                                            fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_clock_domain::set(this, clk);
            fw_reset_domain::set(this, rst);
            reset = fw_input #(bit)::create("reset", this);
            req   = fw_mirror #(fw_rv_if #(des_req_t))::create("req", this);
            rsp   = fw_bundle #(fw_rv_if #(des_rsp_t))::create("rsp", this);
            u_req = fw_rv_get_ep #(des_req_t)::create("u_req", this);
            u_rsp = fw_rv_initiator #(des_rsp_t)::create("u_rsp", this);
            // The shape knob, from the bench (+des_rpc=N): as an integrator
            // would set it, without touching fw_des.
            if ($value$plusargs("des_rpc=%d", rpc))
                fw_param_override #(fw_des::params_t)::set(
                    this, "u_des", fw_des::mk_params(.rounds_per_cycle(rpc)));
            u_des = fw_des::create("u_des", this);
        endfunction

        virtual function void connect();
            rst.drive(reset);
            u_req.pins.connect_up(req);
            u_rsp.pins.connect_up(rsp);
            u_des.req.connect(u_req.t);
            u_des.rsp.connect(u_rsp.t);
        endfunction
    endclass
endpackage

module fw_des_top
    import fw_hdl_pkg::*;
    import des_rv_pkg::*;
    import fw_des_top_pkg::*;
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
    fw_pin_bridge #(bit, "top.clk")             b_clk (.i(clock),     .o());
    fw_pin_bridge #(bit, "top.reset")           b_rst (.i(reset),     .o());
    fw_pin_bridge #(bit, "top.req.valid")       b_qv  (.i(req_valid), .o());
    fw_pin_bridge #(des_req_t, "top.req.data")  b_qd  (.i(req),       .o());
    fw_pin_bridge #(bit, "top.req.ready")       b_qr  (.i(1'b0),      .o(req_ready));
    fw_pin_bridge #(bit, "top.rsp.valid")       b_sv  (.i(1'b0),      .o(rsp_valid));
    fw_pin_bridge #(des_rsp_t, "top.rsp.data")  b_sd  (.i('0),        .o(rsp));
    fw_pin_bridge #(bit, "top.rsp.ready")       b_sr  (.i(rsp_ready), .o());

    fw_des_top_c t;

    initial begin
        t = fw_des_top_c::create("top", null);
        if (__fw_rt::elaborate(t) != 0) begin
            foreach (__fw_rt::diags[i])
                $display("D %s %s", __fw_rt::diags[i].id, __fw_rt::diags[i].path);
            $fatal(1, "fw_des_top: elaboration failed");
        end
    end
endmodule
