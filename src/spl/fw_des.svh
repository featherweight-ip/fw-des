// fw_des: one DES block per request. Takes a des_req_t (direction, 56-bit
// key, 64-bit block) from `req` and puts the result on `rsp`.
//
// The algorithm, not a microarchitecture (des-abstraction.md): get, the key
// schedule and 16 rounds as one loop over locals, put. The direction and key
// travel with each block, so blocks in either direction and under any key
// can follow each other with no drain (perf_opt cannot do that).
//
// The shape is a param, not an edit. `rounds_per_cycle` 0 (the default) puts
// no cycle boundary in the loop: the whole block in the cycle of its
// handshake. N (1, 2, 4, 8) puts `tick` after every N rounds but the last,
// so a block takes 16/N - 1 cycles between its get and its put: N = 1 is
// area_opt's shape. A pipelined shape is a loop annotation, not a param
// (des-abstraction.md §4; needs fw-hdl run-lowering P7 and an engine).
//
// run() is lowered as written once fw-hdl's run-lowering plan lands (P0-P5);
// until then it simulates on fw-hdl-rt-sv.
class fw_des extends fw_component implements fw_run_if;
    typedef struct { int rounds_per_cycle; } params_t;
    static function params_t mk_params(int rounds_per_cycle = 0);
        params_t p;
        p.rounds_per_cycle = rounds_per_cycle;
        return p;
    endfunction
    `fw_component_params
    `fw_component_utils(fw_des)

    fw_port #(fw_get_if #(des_req_t)) req;
    fw_port #(fw_put_if #(des_rsp_t)) rsp;

    virtual function void build();
        req = fw_port #(fw_get_if #(des_req_t))::create("req", this);
        rsp = fw_port #(fw_put_if #(des_rsp_t))::create("rsp", this);
    endfunction

    virtual task run();
        fw_get_if #(des_req_t) gi = req.get_if();
        fw_put_if #(des_rsp_t) pi = rsp.get_if();
        int        n = params.rounds_per_cycle;
        des_req_t  r;
        des_rsp_t  y;
        bit [55:0] cd;
        bit [63:0] lr;

        forever begin
            gi.get(r);
            cd = des_pc1(r.key);
            lr = des_ip(r.data);
            for (int i = 0; i < 16; i++) begin
                cd = des_ks_step(cd, i, r.decrypt);
                lr = des_round(lr, des_pc2(cd));
                if (n != 0 && i != 15 && (i + 1) % n == 0)
                    fw_clock_domain::tick(this);
            end
            // The last round does not swap.
            y.data = des_fp({lr[31:0], lr[63:32]});
            pi.put(y);
        end
    endtask
endclass
