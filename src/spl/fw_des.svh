// fw_des: one DES block per request. Takes a des_req_t (direction, 56-bit
// key, 64-bit block) from `req` and puts the result on `rsp`.
//
// The 16 rounds are one loop in the process with no waits, written as the
// algorithm and not as a microarchitecture: the shape (one round per cycle,
// or a pipeline that takes a block every cycle) is left to lowering. The
// direction travels with each block, so blocks in either direction can follow
// each other with no drain (perf_opt cannot do that).
//
// Decryption runs the key schedule backwards: C16/D16 equal C0/D0 (the left
// rotations sum to 28), so round r rotates right by the shift of round 17-r
// instead of left by its own.
class fw_des extends fw_component implements fw_runnable;
    fw_port #(fw_get_if #(des_req_t)) req;
    fw_port #(fw_put_if #(des_rsp_t)) rsp;

    function new(string name, fw_component parent);
        super.new(name, parent);
        add_runnable(this);
    endfunction

    function void build();
        req = new("req", this);
        rsp = new("rsp", this);
    endfunction

    virtual task run();
        des_req_t  r;
        des_rsp_t  y;
        bit [55:0] cd;
        bit [63:0] lr;
        bit [31:0] t;

        forever begin
            req.t.get(r);
            cd = des_pc1(r.key);
            lr = des_ip(r.data);
            for (int i = 0; i < 16; i++) begin
                if (!r.decrypt)
                    cd = des_rot(cd, SHIFT_T[i], 1'b0);
                else if (i != 0)
                    cd = des_rot(cd, SHIFT_T[16 - i], 1'b1);
                t  = lr[63:32] ^ des_f(lr[31:0], des_pc2(cd));
                lr = {lr[31:0], t};
            end
            // The last round does not swap.
            y.data = des_fp({lr[31:0], lr[63:32]});
            rsp.t.put(y);
        end
    endtask
endclass
