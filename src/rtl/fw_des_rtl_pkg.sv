// The lowering top for fw_des (ppa-plan.md Q2): a clock and a synchronous
// reset domain, and fw_des with its `req`/`rsp` ports left unbound. With
// fw-hdl-fe-sv's `lower` and `lower_run`, fw_des::run() lowers to RTL as
// written, and each unbound std get/put port becomes ready/valid pins
// (`req_valid`, `req_ready`, `req_data`; `rsp_*`), lifted to this top as
// `u_des_req_*`, `u_des_rsp_*`. fw_des_rtl.sv puts them on the reference
// pins.
//
// The shape knob is set as an integrator would, without touching fw_des:
// DES_RPC (a define, default 0) is `rounds_per_cycle`, through
// fw_param_override. The lowering folds it to a constant (one module per
// value).
`include "fw_hdl_macros.svh"
`ifndef DES_RPC
`define DES_RPC 0
`endif

package fw_des_rtl_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import fw_des_spl_pkg::*;

    class fw_des_rtl_c extends fw_component;
        `fw_component_utils(fw_des_rtl_c)

        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_des          u_des;

        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst = fw_reset_domain::create("rst", this,
                                          fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_clock_domain::set(this, clk);
            fw_reset_domain::set(this, rst);
            fw_param_override #(fw_des::params_t)::set(
                this, "u_des", fw_des::mk_params(.rounds_per_cycle(`DES_RPC)));
            u_des = fw_des::create("u_des", this);
        endfunction
    endclass
endpackage
