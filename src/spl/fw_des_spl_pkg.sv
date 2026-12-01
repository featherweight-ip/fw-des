// fw-des process-level model: the DES tables and round helpers (package-level
// pure functions) and the component (fw_des.svh). Payload types come from
// des_rv_pkg, which the reference wrappers share.
//
// Bit numbering follows FIPS 46: bit 1 is the MSB, so table entry n selects
// x[W-n] of a W-bit value. The key is 56 bits, the 64-bit key without its
// parity bits (the LSB of each byte), as upstream des.v takes it.
`include "fw_hdl_macros.svh"

package fw_des_spl_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import des_rv_pkg::*;

    // Initial permutation.
    localparam bit [6:0] IP_T [64] = '{
        58, 50, 42, 34, 26, 18, 10,  2,  60, 52, 44, 36, 28, 20, 12,  4,
        62, 54, 46, 38, 30, 22, 14,  6,  64, 56, 48, 40, 32, 24, 16,  8,
        57, 49, 41, 33, 25, 17,  9,  1,  59, 51, 43, 35, 27, 19, 11,  3,
        61, 53, 45, 37, 29, 21, 13,  5,  63, 55, 47, 39, 31, 23, 15,  7};

    // Final permutation (IP inverse).
    localparam bit [6:0] FP_T [64] = '{
        40,  8, 48, 16, 56, 24, 64, 32,  39,  7, 47, 15, 55, 23, 63, 31,
        38,  6, 46, 14, 54, 22, 62, 30,  37,  5, 45, 13, 53, 21, 61, 29,
        36,  4, 44, 12, 52, 20, 60, 28,  35,  3, 43, 11, 51, 19, 59, 27,
        34,  2, 42, 10, 50, 18, 58, 26,  33,  1, 41,  9, 49, 17, 57, 25};

    // Expansion, 32 -> 48.
    localparam bit [5:0] E_T [48] = '{
        32,  1,  2,  3,  4,  5,   4,  5,  6,  7,  8,  9,
         8,  9, 10, 11, 12, 13,  12, 13, 14, 15, 16, 17,
        16, 17, 18, 19, 20, 21,  20, 21, 22, 23, 24, 25,
        24, 25, 26, 27, 28, 29,  28, 29, 30, 31, 32,  1};

    // Permutation after the S-boxes.
    localparam bit [5:0] P_T [32] = '{
        16,  7, 20, 21, 29, 12, 28, 17,   1, 15, 23, 26,  5, 18, 31, 10,
         2,  8, 24, 14, 32, 27,  3,  9,  19, 13, 30,  6, 22, 11,  4, 25};

    // Permuted choice 1, 64 -> 56 (entries index the 64-bit key with parity).
    localparam bit [6:0] PC1_T [56] = '{
        57, 49, 41, 33, 25, 17,  9,   1, 58, 50, 42, 34, 26, 18,
        10,  2, 59, 51, 43, 35, 27,  19, 11,  3, 60, 52, 44, 36,
        63, 55, 47, 39, 31, 23, 15,   7, 62, 54, 46, 38, 30, 22,
        14,  6, 61, 53, 45, 37, 29,  21, 13,  5, 28, 20, 12,  4};

    // Permuted choice 2, 56 -> 48.
    localparam bit [5:0] PC2_T [48] = '{
        14, 17, 11, 24,  1,  5,   3, 28, 15,  6, 21, 10,
        23, 19, 12,  4, 26,  8,  16,  7, 27, 20, 13,  2,
        41, 52, 31, 37, 47, 55,  30, 40, 51, 45, 33, 48,
        44, 49, 39, 56, 34, 53,  46, 42, 50, 36, 29, 32};

    // Left rotations of C and D before each round (they sum to 28).
    localparam bit [1:0] SHIFT_T [16] = '{1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1};

    // S1..S8, 64 entries each, row-major (row = bits 1,6; column = bits 2..5).
    localparam bit [3:0] SBOX_T [512] = '{
        // S1
        14,  4, 13,  1,  2, 15, 11,  8,  3, 10,  6, 12,  5,  9,  0,  7,
         0, 15,  7,  4, 14,  2, 13,  1, 10,  6, 12, 11,  9,  5,  3,  8,
         4,  1, 14,  8, 13,  6,  2, 11, 15, 12,  9,  7,  3, 10,  5,  0,
        15, 12,  8,  2,  4,  9,  1,  7,  5, 11,  3, 14, 10,  0,  6, 13,
        // S2
        15,  1,  8, 14,  6, 11,  3,  4,  9,  7,  2, 13, 12,  0,  5, 10,
         3, 13,  4,  7, 15,  2,  8, 14, 12,  0,  1, 10,  6,  9, 11,  5,
         0, 14,  7, 11, 10,  4, 13,  1,  5,  8, 12,  6,  9,  3,  2, 15,
        13,  8, 10,  1,  3, 15,  4,  2, 11,  6,  7, 12,  0,  5, 14,  9,
        // S3
        10,  0,  9, 14,  6,  3, 15,  5,  1, 13, 12,  7, 11,  4,  2,  8,
        13,  7,  0,  9,  3,  4,  6, 10,  2,  8,  5, 14, 12, 11, 15,  1,
        13,  6,  4,  9,  8, 15,  3,  0, 11,  1,  2, 12,  5, 10, 14,  7,
         1, 10, 13,  0,  6,  9,  8,  7,  4, 15, 14,  3, 11,  5,  2, 12,
        // S4
         7, 13, 14,  3,  0,  6,  9, 10,  1,  2,  8,  5, 11, 12,  4, 15,
        13,  8, 11,  5,  6, 15,  0,  3,  4,  7,  2, 12,  1, 10, 14,  9,
        10,  6,  9,  0, 12, 11,  7, 13, 15,  1,  3, 14,  5,  2,  8,  4,
         3, 15,  0,  6, 10,  1, 13,  8,  9,  4,  5, 11, 12,  7,  2, 14,
        // S5
         2, 12,  4,  1,  7, 10, 11,  6,  8,  5,  3, 15, 13,  0, 14,  9,
        14, 11,  2, 12,  4,  7, 13,  1,  5,  0, 15, 10,  3,  9,  8,  6,
         4,  2,  1, 11, 10, 13,  7,  8, 15,  9, 12,  5,  6,  3,  0, 14,
        11,  8, 12,  7,  1, 14,  2, 13,  6, 15,  0,  9, 10,  4,  5,  3,
        // S6
        12,  1, 10, 15,  9,  2,  6,  8,  0, 13,  3,  4, 14,  7,  5, 11,
        10, 15,  4,  2,  7, 12,  9,  5,  6,  1, 13, 14,  0, 11,  3,  8,
         9, 14, 15,  5,  2,  8, 12,  3,  7,  0,  4, 10,  1, 13, 11,  6,
         4,  3,  2, 12,  9,  5, 15, 10, 11, 14,  1,  7,  6,  0,  8, 13,
        // S7
         4, 11,  2, 14, 15,  0,  8, 13,  3, 12,  9,  7,  5, 10,  6,  1,
        13,  0, 11,  7,  4,  9,  1, 10, 14,  3,  5, 12,  2, 15,  8,  6,
         1,  4, 11, 13, 12,  3,  7, 14, 10, 15,  6,  8,  0,  5,  9,  2,
         6, 11, 13,  8,  1,  4, 10,  7,  9,  5,  0, 15, 14,  2,  3, 12,
        // S8
        13,  2,  8,  4,  6, 15, 11,  1, 10,  9,  3, 14,  5,  0, 12,  7,
         1, 15, 13,  8, 10,  3,  7,  4, 12,  5,  6, 11,  0, 14,  9,  2,
         7, 11,  4,  1,  9, 12, 14,  2,  0,  6, 10, 13, 15,  3,  5,  8,
         2,  1, 14,  7,  4, 10,  8, 13, 15, 12,  9,  0,  3,  5,  6, 11};

    function automatic bit [63:0] des_ip(bit [63:0] x);
        bit [63:0] y;
        for (int i = 0; i < 64; i++)
            y[63 - i] = x[64 - IP_T[i]];
        return y;
    endfunction

    function automatic bit [63:0] des_fp(bit [63:0] x);
        bit [63:0] y;
        for (int i = 0; i < 64; i++)
            y[63 - i] = x[64 - FP_T[i]];
        return y;
    endfunction

    // The 56-bit key as {C0, D0}: PC-1 of the key with zero parity bits put
    // back (PC-1 never selects them).
    function automatic bit [55:0] des_pc1(bit [55:0] key);
        bit [63:0] k;
        bit [55:0] cd;
        for (int b = 0; b < 8; b++)
            k[63 - 8*b -: 8] = {key[55 - 7*b -: 7], 1'b0};
        for (int i = 0; i < 56; i++)
            cd[55 - i] = k[64 - PC1_T[i]];
        return cd;
    endfunction

    function automatic bit [47:0] des_pc2(bit [55:0] cd);
        bit [47:0] k;
        for (int i = 0; i < 48; i++)
            k[47 - i] = cd[56 - PC2_T[i]];
        return k;
    endfunction

    // Rotate C and D (each 28 bits) left (decrypt = 0) or right by n.
    function automatic bit [55:0] des_rot(bit [55:0] cd, bit [1:0] n, bit right);
        bit [27:0] c, d;
        c = cd[55:28];
        d = cd[27:0];
        if (right) begin
            if (n == 2) begin c = {c[1:0], c[27:2]}; d = {d[1:0], d[27:2]}; end
            else        begin c = {c[0],   c[27:1]}; d = {d[0],   d[27:1]}; end
        end else begin
            if (n == 2) begin c = {c[25:0], c[27:26]}; d = {d[25:0], d[27:26]}; end
            else        begin c = {c[26:0], c[27]};    d = {d[26:0], d[27]};    end
        end
        return {c, d};
    endfunction

    // The round function f(R, K): expand, mix in the subkey, S-boxes, P.
    function automatic bit [31:0] des_f(bit [31:0] r, bit [47:0] k);
        bit [47:0] x;
        bit [31:0] s;
        bit [31:0] y;
        for (int i = 0; i < 48; i++)
            x[47 - i] = r[32 - E_T[i]];
        x = x ^ k;
        for (int b = 0; b < 8; b++) begin
            bit [5:0] six;
            six = x[47 - 6*b -: 6];
            s[31 - 4*b -: 4] = SBOX_T[{3'(b), six[5], six[0], six[4:1]}];
        end
        for (int i = 0; i < 32; i++)
            y[31 - i] = s[32 - P_T[i]];
        return y;
    endfunction

    // One step of the key schedule before round i (0..15). Encryption rotates
    // C and D left by SHIFT_T[i]. Decryption runs the schedule backwards:
    // C16/D16 equal C0/D0 (the shifts sum to 28), so round i rotates right
    // by the shift of round 16-i, and round 0 not at all.
    function automatic bit [55:0] des_ks_step(bit [55:0] cd, int i, bit decrypt);
        if (!decrypt) return des_rot(cd, SHIFT_T[i], 1'b0);
        if (i == 0)   return cd;
        return des_rot(cd, SHIFT_T[16 - i], 1'b1);
    endfunction

    // One Feistel round on {L, R} with subkey k: {R, L ^ f(R, k)}.
    function automatic bit [63:0] des_round(bit [63:0] lr, bit [47:0] k);
        return {lr[31:0], lr[63:32] ^ des_f(lr[31:0], k)};
    endfunction

    `include "fw_des.svh"
endpackage
