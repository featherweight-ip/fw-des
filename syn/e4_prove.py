"""E4: prove a DES design's optimized run netlist equivalent to its
unoptimized one, unbounded (zuspec-synth proc/seqequiv.prove: signal
correspondence on the miter, bounded check from reset when not inductive).

    python syn/e4_prove.py --design rpc1 [--budget s] [--k 8] [--sby DIR] [--mutate]

--sby DIR also asks SymbiYosys (abc pdr) the same question (miter in DIR/<n>);
--mutate flips bit 0 of the optimized rsp_data wire (both checks must fail).
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from solve_cones import capture_netlists  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc1")
    ap.add_argument("--budget", type=float, default=None, help="optimizer budget (s)")
    ap.add_argument("--k", type=int, default=8, help="bounded check depth when not inductive")
    ap.add_argument("--timeout", type=float, default=None, help="bounded check budget (s)")
    ap.add_argument("--sby", default=None, help="also prove with sby abc pdr, work dir")
    ap.add_argument("--sby-timeout", type=float, default=None)
    ap.add_argument("--nodes", default="all", choices=["all", "flops"],
                    help="correspondence candidates: every signal, or registers only")
    ap.add_argument("--sby-only", action="store_true", help="skip signal correspondence")
    ap.add_argument("--mutate", action="store_true", help="rsp_data ^ 1 on the optimized side")
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    from zuspec.synth.proc import term as T
    from zuspec.synth.proc.seqequiv import prove, prove_sby

    t0 = time.monotonic()
    before = capture_netlists(a.design, False)
    after = capture_netlists(a.design, True, budget_s=a.budget)
    print(f"{a.design}: {len(before)} netlists captured in {time.monotonic() - t0:.1f} s")
    if a.mutate:
        for o in after:
            o.wires = [(n, T.xor(t, T.const(1, t.w)) if n == "rsp_data" else t)
                       for n, t in o.wires]
    bad = 0
    for b, o in zip(before, after):
        rb = sum(r.w for r in b.regs)
        ro = sum(r.w for r in o.regs)
        print(f"  {b.name}: {rb} -> {ro} reg bits", flush=True)
        if not a.sby_only:
            r = prove(b, o, bmc_k=a.k, timeout_s=a.timeout, log=print if a.v else None,
                      nodes=a.nodes)
            print(f"    correspondence: {r.describe()}")
            for n in r.notes:
                print(f"    {n}")
            bad += r.status != "equal"
        if a.sby:
            st, sec = prove_sby(b, o, os.path.join(a.sby, b.name), timeout_s=a.sby_timeout)
            print(f"    sby abc pdr: {st} in {sec:.1f} s", flush=True)
            bad += st != "PASS"
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
