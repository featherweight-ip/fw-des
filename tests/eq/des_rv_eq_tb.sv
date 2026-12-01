// Side by side: one request stream into two DES cores on ready/valid pins,
// the two response streams compared in order (des-plan.md step 3). A is the
// design under test (fw_des_top now, the lowered netlist later), B a reference
// wrapper (des_ao_rv or des_po_rv). Each side has its own random gaps on
// req_valid and backpressure on rsp_ready, so the two see different timing.
//
// The stream: both directions of every known-answer vector (des_vectors.svh),
// then +n_rand random requests (key, block and direction). The known answers
// are also checked on both sides, so a fault common to A and B is caught there.
//
//   +define+DES_EQ_A=<module> +define+DES_EQ_B=<module>
//   +seed=<n>  +n_rand=<n> (2000)  +valid_pct=<0..100>  +ready_pct=<0..100>
//   +grouped   one direction at a time (des_po_rv drains on a change)
//   +lockstep  A and B get the same gaps and backpressure, and their pins
//              must match on every cycle (A against the class model it was
//              lowered from: the same timing, edge for edge)
//   +rate_check[=L]  A must take one request and give one response per cycle
//              (a pipelined A, L cycles latency, L default 0): input always
//              valid, output always ready; fails if A drops req_ready while a
//              request waits after its first accept, or A's last response
//              comes after cycle n_req + L + 2
`ifndef DES_EQ_A
`define DES_EQ_A fw_des_top
`endif
`ifndef DES_EQ_B
`define DES_EQ_B des_ao_rv
`endif

module des_rv_eq_tb;
    import des_rv_pkg::*;

    `include "des_vectors.svh"

    logic clock = 0, reset = 1;
    always #5 clock = ~clock;

    des_req_t a_req, b_req;
    logic     a_req_valid = 0, a_req_ready, b_req_valid = 0, b_req_ready;
    des_rsp_t a_rsp, b_rsp;
    logic     a_rsp_valid, a_rsp_ready = 0, b_rsp_valid, b_rsp_ready = 0;

    `DES_EQ_A u_a (
        .clock, .reset,
        .req(a_req), .req_valid(a_req_valid), .req_ready(a_req_ready),
        .rsp(a_rsp), .rsp_valid(a_rsp_valid), .rsp_ready(a_rsp_ready));
    `DES_EQ_B u_b (
        .clock, .reset,
        .req(b_req), .req_valid(b_req_valid), .req_ready(b_req_ready),
        .rsp(b_rsp), .rsp_valid(b_rsp_valid), .rsp_ready(b_rsp_ready));

    logic [183:0] vec [DES_NVEC] = DES_VEC;
    des_req_t     reqs [$];
    logic [63:0]  kat [$];          // known answer per request
    bit           has_kat [$];      // 0 for the random requests
    logic [63:0]  a_q [$], b_q [$]; // responses not yet compared
    int           a_n, b_n;         // requests sent on each side
    int           a_got, b_got;     // responses taken on each side
    longint       a_last, b_last;   // cycle of each side's last response
    int           n_req, n_cmp, n_err, n_kat;
    int           valid_pct = 70, ready_pct = 70, n_rand = 2000;
    longint       cycles;
    bit           lockstep;
    int           n_step;           // cycles where the pins differ (lockstep)
    bit           rate_check;
    int           rate_lat;         // L of +rate_check=L
    bit           a_accepted;       // A has taken its first request
    int           n_stall;          // cycles A held off a waiting request

    function automatic void add(des_req_t r, logic [63:0] k, bit h = 1);
        reqs.push_back(r);
        kat.push_back(k);
        has_kat.push_back(h);
    endfunction

    initial begin
        int seed;
        bit grouped;
        if ($value$plusargs("seed=%d", seed)) void'($urandom(seed));
        void'($value$plusargs("valid_pct=%d", valid_pct));
        void'($value$plusargs("ready_pct=%d", ready_pct));
        void'($value$plusargs("n_rand=%d", n_rand));
        grouped = $test$plusargs("grouped");
        lockstep = $test$plusargs("lockstep");
        rate_check = $test$plusargs("rate_check");
        if (rate_check) begin
            void'($value$plusargs("rate_check=%d", rate_lat));
            valid_pct = 100;
            ready_pct = 100;
        end

        for (int i = 0; i < DES_NVEC; i++) begin
            des_req_t e, d;
            e.decrypt = 0; e.key = vec[i][183:128]; e.data = vec[i][127:64];
            d.decrypt = 1; d.key = vec[i][183:128]; d.data = vec[i][63:0];
            if (grouped || $urandom_range(1) != 0) begin add(e, vec[i][63:0]); add(d, vec[i][127:64]); end
            else                                   begin add(d, vec[i][127:64]); add(e, vec[i][63:0]); end
        end
        for (int i = 0; i < n_rand; i++) begin
            des_req_t r;
            r.key     = 56'({$urandom, $urandom});
            r.data    = {$urandom, $urandom};
            r.decrypt = grouped ? (i >= n_rand / 2) : 1'($urandom_range(1));
            add(r, '0, 0);
        end
        if (grouped) begin
            // All encrypts, then all decrypts.
            des_req_t e [$], d [$];
            logic [63:0] ek [$], dk [$];
            bit eh [$], dh [$];
            foreach (reqs[i])
                if (reqs[i].decrypt) begin d.push_back(reqs[i]); dk.push_back(kat[i]); dh.push_back(has_kat[i]); end
                else                 begin e.push_back(reqs[i]); ek.push_back(kat[i]); eh.push_back(has_kat[i]); end
            reqs    = {e, d};
            kat     = {ek, dk};
            has_kat = {eh, dh};
        end
        n_req = reqs.size();
        $display("[tb] A=%s B=%s: %0d requests (%0d known-answer)",
                 `"`DES_EQ_A`", `"`DES_EQ_B`", n_req, 2 * DES_NVEC);

        repeat (4) @(posedge clock);
        reset <= 0;
    end

    // Drivers: req_valid, once raised, stays up until accepted.
    always @(posedge clock) begin
        if (!reset) begin
            bit av, ar, bv, br;
            av = $urandom_range(99) < valid_pct;
            ar = $urandom_range(99) < ready_pct;
            bv = lockstep ? av : $urandom_range(99) < valid_pct;
            br = lockstep ? ar : $urandom_range(99) < ready_pct;
            if (a_req_valid && a_req_ready) a_req_valid <= 0;
            if ((!a_req_valid || a_req_ready) && a_n < n_req && av) begin
                a_req <= reqs[a_n]; a_req_valid <= 1; a_n++;
            end
            a_rsp_ready <= ar;

            if (b_req_valid && b_req_ready) b_req_valid <= 0;
            if ((!b_req_valid || b_req_ready) && b_n < n_req && bv) begin
                b_req <= reqs[b_n]; b_req_valid <= 1; b_n++;
            end
            b_rsp_ready <= br;
        end
    end

    // Lockstep: the same pins on both sides, every cycle.
    always @(posedge clock) begin
        if (!reset && lockstep && (a_req_ready !== b_req_ready || a_rsp_valid !== b_rsp_valid
                                   || (a_rsp_valid && a_rsp.data !== b_rsp.data))) begin
            if (n_step < 10)
                $display("[tb] ERROR: cycle %0d: A req_ready %b rsp_valid %b, B req_ready %b rsp_valid %b",
                         cycles, a_req_ready, a_rsp_valid, b_req_ready, b_rsp_valid);
            n_step++;
            n_err++;
        end
    end

    // Rate: once A has accepted, a waiting request is taken every cycle.
    always @(posedge clock) begin
        if (!reset && rate_check) begin
            if (a_accepted && a_req_valid && !a_req_ready) begin
                if (n_stall < 10)
                    $display("[tb] ERROR: cycle %0d: rate: A req_ready low with a request waiting", cycles);
                n_stall++;
                n_err++;
            end
            if (a_req_valid && a_req_ready) a_accepted = 1;
        end
    end

    function automatic void check_kat(string side, int idx, logic [63:0] got);
        if (!has_kat[idx]) return;
        if (got !== kat[idx]) begin
            if (n_err < 10)
                $display("[tb] ERROR: %s rsp %0d: known answer %h, got %h", side, idx, kat[idx], got);
            n_err++;
        end
        n_kat++;
    endfunction

    // Collect each side, compare in order.
    always @(posedge clock) begin
        if (!reset) cycles++;
        if (!reset && a_rsp_valid && a_rsp_ready) begin
            if (a_got >= n_req) begin $display("[tb] ERROR: A: extra response"); n_err++; end
            else begin check_kat("A", a_got, a_rsp.data); a_q.push_back(a_rsp.data); end
            a_got++; a_last = cycles;
        end
        if (!reset && b_rsp_valid && b_rsp_ready) begin
            if (b_got >= n_req) begin $display("[tb] ERROR: B: extra response"); n_err++; end
            else begin check_kat("B", b_got, b_rsp.data); b_q.push_back(b_rsp.data); end
            b_got++; b_last = cycles;
        end
        while (a_q.size() != 0 && b_q.size() != 0) begin
            logic [63:0] x, y;
            x = a_q.pop_front();
            y = b_q.pop_front();
            if (x !== y) begin
                if (n_err < 10)
                    $display("[tb] ERROR: rsp %0d (%s key %h data %h): A %h, B %h", n_cmp,
                             reqs[n_cmp].decrypt ? "dec" : "enc", reqs[n_cmp].key,
                             reqs[n_cmp].data, x, y);
                n_err++;
            end
            n_cmp++;
        end
        if (a_got == n_req && b_got == n_req) begin
            $display("[tb] %0d compared, %0d known answers, %0d errors; last response: A cycle %0d, B cycle %0d",
                     n_cmp, n_kat, n_err, a_last, b_last);
            if (lockstep)
                $display("[tb] lockstep: %0d cycles, %0d with different pins", cycles, n_step);
            if (rate_check) begin
                $display("[tb] rate: latency %0d, last response at cycle %0d (limit %0d), %0d stalls",
                         rate_lat, a_last, n_req + rate_lat + 2, n_stall);
                if (a_last > longint'(n_req + rate_lat + 2)) begin
                    $display("[tb] ERROR: rate: A's last response at cycle %0d > %0d", a_last, n_req + rate_lat + 2);
                    n_err++;
                end
            end
            if (n_err == 0 && n_cmp == n_req) $display("[tb] PASS");
            else                              $error("[tb] FAIL");
            $finish;
        end
    end

    initial begin
        #50ms;
        $fatal(1, "[tb] FAIL: timeout (A %0d, B %0d of %0d responses)", a_got, b_got, n_req);
    end
endmodule
