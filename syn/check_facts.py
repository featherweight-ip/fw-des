"""Check the facts a lowered DES netlist carries (plan Z1b).

    dfm run rtl-elab-rpc1                       # once: the elaborated IR
    python syn/check_facts.py [--design rpc1] [--opt] [-k 8] [--timeout 60]

Captures the run lowering's netlist (as syn/solve_cones.py does; after
``optimize`` with --opt), then runs ``zuspec.synth.proc.facts.check_facts``
on it: one line per fact, then a count per status and the time.
Exits 1 when a fact fails or an endpoint's names are missing.
"""
import argparse
import collections
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from solve_cones import capture_netlists  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc1")
    ap.add_argument("--opt", action="store_true", help="the netlist after optimize")
    ap.add_argument("-k", type=int, default=8, help="cycles for the bounded check")
    ap.add_argument("--timeout", type=float, default=None, help="budget per check (s)")
    a = ap.parse_args()
    from zuspec.synth.proc.facts import check_facts
    bad = 0
    for nl in capture_netlists(a.design, a.opt):
        t0 = time.monotonic()
        res = check_facts(nl, k=a.k, timeout_s=a.timeout)
        dt = time.monotonic() - t0
        for r in res:
            print(f"  {r}")
        n = collections.Counter(r.status for r in res)
        bad += n["failed"] + n["missing"]
        print(f"{a.design}{' opt' if a.opt else ''} {nl.name}: {len(res)} facts, "
              + ", ".join(f"{s} {c}" for s, c in sorted(n.items())) + f"; {dt:.1f} s")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
