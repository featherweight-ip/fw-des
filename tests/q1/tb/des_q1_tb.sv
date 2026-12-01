// ppa-plan Q1: the lowered des_q1_top (perm.ip and perm.pc1, 16 cycles of
// des_q1_round, perm.fp; tests/q1/sv/des_q1_pkg.sv) on every known-answer
// vector, both directions. A block loads in one cycle and is done 16 cycles
// later.
module des_q1_tb;
    `include "des_vectors.svh"

    logic        clk = 0, reset = 1, load = 0, decrypt = 0;
    logic [63:0] data, dout;
    logic [55:0] key;
    always #5 clk = ~clk;

    q1_top u (.clk, .reset, .load, .decrypt, .data, .key, .dout);

    logic [183:0] vec [DES_NVEC] = DES_VEC;
    int n_err, n;

    task automatic run(bit dec, logic [55:0] k, logic [63:0] d, logic [63:0] want);
        @(negedge clk);
        load = 1; decrypt = dec; key = k; data = d;
        @(negedge clk);
        load = 0; data = 'x;
        repeat (16) @(negedge clk);
        if (dout !== want) begin
            if (n_err < 10)
                $display("[tb] ERROR: %s key %h data %h: want %h, got %h",
                         dec ? "dec" : "enc", k, d, want, dout);
            n_err++;
        end
        n++;
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset = 0;
        for (int i = 0; i < DES_NVEC; i++) begin
            run(0, vec[i][183:128], vec[i][127:64], vec[i][63:0]);
            run(1, vec[i][183:128], vec[i][63:0], vec[i][127:64]);
        end
        $display("[tb] %0d blocks, %0d errors", n, n_err);
        if (n_err == 0) $display("[tb] PASS");
        else            $error("[tb] FAIL");
        $finish;
    end
endmodule
