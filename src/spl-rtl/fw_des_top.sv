// fw_des on the same ready/valid pins as the reference wrappers (des_ao_rv,
// des_po_rv): `req` through fw_rv_target_xtor, `rsp` through
// fw_rv_initiator_xtor. Benches swap it in for either wrapper unchanged.
module fw_des_top
    import fw_hdl_pkg::*;
    import fw_rv_pkg::*;
    import des_rv_pkg::*;
    import fw_des_spl_pkg::*;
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
    fw_rv_target_xtor #(.T(des_req_t)) u_req (
        .clock(clock), .reset(reset),
        .data(req), .valid(req_valid), .ready(req_ready));
    fw_rv_initiator_xtor #(.T(des_rsp_t)) u_rsp (
        .clock(clock), .reset(reset),
        .data(rsp), .valid(rsp_valid), .ready(rsp_ready));

    // The bind is written out rather than with `fw_root_begin`/`fw_root_bind_port`:
    // the component's ports share their names with this module's pins, and a
    // bare `req` in the bind class resolves to the pin under Verilator.
    // `this.` reaches the inherited port.
    class fw_des_top_bind extends fw_component_root #(fw_des);
        function new(string name);
            super.new(name);
        endfunction

        virtual function void connect();
            fw_get_from_rv_bridge #(des_req_t) req_br;
            fw_put_to_rv_bridge #(des_rsp_t)   rsp_br;
            super.connect();
            req_br = new("req", this, u_req.u_if);
            rsp_br = new("rsp", this, u_rsp.u_if);
            this.req.connect(req_br);
            this.rsp.connect(rsp_br);
        endfunction
    endclass

    fw_root #(.Tbind(fw_des_top_bind)) u_root (.clock(clock), .reset(reset));
endmodule
