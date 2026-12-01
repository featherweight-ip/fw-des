// ppa-plan Q1's reference round: freecores' crp (E, the subkey XOR, the
// S-boxes, P) and the Feistel XOR, as des_q1_f (des_round) computes it.
module des_q1_ref_f (
    input  [63:0] lr_i,
    input  [47:0] k,
    output [63:0] lr_o
);
    wire [1:32] p;
    crp u (.P(p), .R(lr_i[31:0]), .K_sub(k));
    assign lr_o = {lr_i[31:0], lr_i[63:32] ^ p};
endmodule
