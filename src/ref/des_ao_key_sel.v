// Upstream area_opt/des.v instantiates `key_sel`, but area_opt/key_sel.v (the
// 2004 Sakamoto rewrite) names its module `key_selh`, so area_opt does not
// elaborate as shipped. (Upstream's des_test_ao FuseSoC target builds perf_opt,
// which is why this went unnoticed.) This shim supplies `key_sel` over
// `key_selh` so the upstream files stay unmodified.
module key_sel(K_sub, K, roundSel, decrypt);
output	[1:48]	K_sub;
input	[55:0]	K;
input	[3:0]	roundSel;
input		decrypt;

key_selh u0(.K_sub(K_sub), .K(K), .roundSel(roundSel), .decrypt(decrypt));
endmodule
