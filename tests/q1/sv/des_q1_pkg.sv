// ppa-plan Q1: the round datapath through today's step()/comb() lowering,
// before any process work. Two test-only components, both written with the
// shared fw_des_spl_pkg functions that fw_des's run() uses:
//
//   des_q1_round  step(): one round a cycle on {L, R} and {C, D}. load takes
//                 an already permuted block (IP) and key (PC-1); 16 steps
//                 later lr holds R16/L16 before the final swap. No IP, FP or
//                 PC-1 inside: what is left is the subkey (rotate, PC-2), E,
//                 the S-boxes, P and the XORs, and the round counter.
//   des_q1_f      comb(): des_round alone: E, the S-boxes, P and the XORs.
//   des_q1_perm   comb(): IP, FP, PC-1 and PC-2 alone. Each is a loop over a
//                 localparam table, so it must synthesize to wires: 0 LUTs.
//
// des_q1_top puts round and perm together into a full iterative DES
// (perm.ip and perm.pc1 in front of round, perm.fp behind it); the bench
// runs the known-answer vectors through it. des_q1_f_top holds des_q1_f.
// Each top has a clock and a reset pin, and every child signal on a pin.
`include "fw_hdl_macros.svh"

package des_q1_pkg;
    import fw_hdl_pkg::*;
    import fw_des_spl_pkg::*;

    class des_q1_round extends fw_component implements fw_step_if;
        `fw_component_utils(des_q1_round)
        fw_input  #(bit)        load;
        fw_input  #(bit)        decrypt;
        fw_input  #(bit [63:0]) din;     // IP(block)
        fw_input  #(bit [55:0]) kin;     // PC-1(key)
        fw_output #(bit [63:0]) lr;      // {L, R} after the last step
        bit [55:0] cd;
        bit        dec;
        bit [3:0]  idx;

        virtual function void build();
            load    = fw_input  #(bit)::create("load", this);
            decrypt = fw_input  #(bit)::create("decrypt", this);
            din     = fw_input  #(bit [63:0])::create("din", this);
            kin     = fw_input  #(bit [55:0])::create("kin", this);
            lr      = fw_output #(bit [63:0])::create("lr", this);
        endfunction

        virtual function void step();
            bit [55:0] c;
            if (load.read()) begin
                lr.write(din.read());
                cd  = kin.read();
                dec = decrypt.read();
                idx = 4'd0;
            end else begin
                c = des_ks_step(cd, idx, dec);
                lr.write(des_round(lr.read(), des_pc2(c)));
                cd  = c;
                idx = idx + 4'd1;
            end
        endfunction
    endclass

    class des_q1_perm extends fw_component implements fw_comb_if;
        `fw_component_utils(des_q1_perm)
        fw_input  #(bit [63:0]) x;
        fw_input  #(bit [55:0]) key;
        fw_input  #(bit [55:0]) cd;
        fw_output #(bit [63:0]) ip;
        fw_output #(bit [63:0]) fp;
        fw_output #(bit [55:0]) pc1;
        fw_output #(bit [47:0]) pc2;

        virtual function void build();
            x   = fw_input  #(bit [63:0])::create("x", this);
            key = fw_input  #(bit [55:0])::create("key", this);
            cd  = fw_input  #(bit [55:0])::create("cd", this);
            ip  = fw_output #(bit [63:0])::create("ip", this);
            fp  = fw_output #(bit [63:0])::create("fp", this);
            pc1 = fw_output #(bit [55:0])::create("pc1", this);
            pc2 = fw_output #(bit [47:0])::create("pc2", this);
        endfunction

        virtual function void comb();
            ip.write(des_ip(x.read()));
            fp.write(des_fp(x.read()));
            pc1.write(des_pc1(key.read()));
            pc2.write(des_pc2(cd.read()));
        endfunction
    endclass

    class des_q1_f extends fw_component implements fw_comb_if;
        `fw_component_utils(des_q1_f)
        fw_input  #(bit [63:0]) lr_i;
        fw_input  #(bit [47:0]) k;
        fw_output #(bit [63:0]) lr_o;
        virtual function void build();
            lr_i = fw_input  #(bit [63:0])::create("lr_i", this);
            k    = fw_input  #(bit [47:0])::create("k", this);
            lr_o = fw_output #(bit [63:0])::create("lr_o", this);
        endfunction
        virtual function void comb();
            lr_o.write(des_round(lr_i.read(), k.read()));
        endfunction
    endclass

    // {L, R} -> {R, L}: the swap after round 16.
    class swap extends fw_component implements fw_comb_if;
        `fw_component_utils(swap)
        fw_input  #(bit [63:0]) i;
        fw_output #(bit [63:0]) o;
        virtual function void build();
            i = fw_input  #(bit [63:0])::create("i", this);
            o = fw_output #(bit [63:0])::create("o", this);
        endfunction
        virtual function void comb();
            o.write({i.read()[31:0], i.read()[63:32]});
        endfunction
    endclass

    // The tops: a clock, a synchronous active-high reset from a pin, and
    // every child signal on a pin.
    virtual class des_q1_base extends fw_component;
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_input #(bit) reset;
        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst = fw_reset_domain::create("rst", this,
                                          fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_clock_domain::set(this, clk);
            fw_reset_domain::set(this, rst);
            reset = fw_input #(bit)::create("reset", this);
        endfunction
        virtual function void connect();
            rst.drive(reset);
        endfunction
    endclass

    // des_round alone (comb), for its LUTs against freecores' crp.
    class des_q1_f_top extends des_q1_base;
        `fw_component_utils(des_q1_f_top)
        fw_input  #(bit [63:0]) lr_i;
        fw_input  #(bit [47:0]) k;
        fw_output #(bit [63:0]) lr_o;
        des_q1_f                u;
        virtual function void build();
            super.build();
            lr_i = fw_input  #(bit [63:0])::create("lr_i", this);
            k    = fw_input  #(bit [47:0])::create("k", this);
            lr_o = fw_output #(bit [63:0])::create("lr_o", this);
            u = des_q1_f::create("u", this);
        endfunction
        virtual function void connect();
            super.connect();
            u.lr_i.connect(lr_i);
            u.k.connect(k);
            lr_o.connect(u.lr_o);
        endfunction
    endclass

    // A full iterative DES: perm's IP and PC-1 in front of the round, a
    // second perm's FP behind it (on {R16, L16}, the swapped lr).
    class des_q1_top extends des_q1_base;
        `fw_component_utils(des_q1_top)
        fw_input  #(bit)        load;
        fw_input  #(bit)        decrypt;
        fw_input  #(bit [63:0]) data;
        fw_input  #(bit [55:0]) key;
        fw_output #(bit [63:0]) dout;
        des_q1_perm             pi;
        des_q1_perm             po;
        des_q1_round            u;
        swap                    sw;
        virtual function void build();
            super.build();
            load    = fw_input  #(bit)::create("load", this);
            decrypt = fw_input  #(bit)::create("decrypt", this);
            data    = fw_input  #(bit [63:0])::create("data", this);
            key     = fw_input  #(bit [55:0])::create("key", this);
            dout    = fw_output #(bit [63:0])::create("dout", this);
            pi = des_q1_perm::create("pi", this);
            po = des_q1_perm::create("po", this);
            u  = des_q1_round::create("u", this);
            sw = swap::create("sw", this);
        endfunction
        virtual function void connect();
            super.connect();
            pi.x.connect(data);
            pi.key.connect(key);
            pi.cd.connect(key);
            u.load.connect(load);
            u.decrypt.connect(decrypt);
            u.din.connect(pi.ip);
            u.kin.connect(pi.pc1);
            sw.i.connect(u.lr);
            po.x.connect(sw.o);
            po.key.connect(key);
            po.cd.connect(key);
            dout.connect(po.fp);
        endfunction
    endclass
endpackage
