"""D1.2: search the DES shapes for a goal; print the curve and the pick.

    python syn/d1_search.py [--views rpc1,rpc4,...] [--budget s]
                            [--period ns] [--rate items/cycle] [--inreg]

Each view of syn/d1_estimate.py is one shape (its elab design and EmitSV
options); it is lowered in-process and costed (zuspec.synth.proc.shape_search).
The table marks the Pareto points (*) and the pick (>): the least LUT4 whose
estimated period and rate meet the goal. --inreg times the pin paths from
registered inputs (Q5's 'registered'); default leaves them out, as nextpnr.
"""
import argparse
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from d1_estimate import VIEWS, capture  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--views", default=",".join(VIEWS))
    ap.add_argument("--budget", type=float, default=60.0)
    ap.add_argument("--period", type=float, default=None)
    ap.add_argument("--rate", type=float, default=None)
    ap.add_argument("--inreg", action="store_true")
    a = ap.parse_args()
    from zuspec.synth.proc.shape import Shape
    from zuspec.synth.proc.shape_search import Goal, search
    shapes = [Shape(name=v, params=(("view", v),), cycles=VIEWS[v][2],
                    optimize_budget_s=a.budget) for v in a.views.split(",")]

    def build(s):
        t0 = time.time()
        nl, _ = capture(dict(s.params)["view"], True, s.optimize_budget_s)
        print(f"  built {s.name} in {time.time() - t0:.1f} s", flush=True)
        return nl
    goal = Goal(period_ns=a.period, rate=a.rate)
    r = search(build, shapes, "ecp5-s6", goal,
               input_delay=None if a.inreg else -math.inf)
    print(f"goal: period <= {a.period} ns, rate >= {a.rate} items/cycle")
    print(r.table())
    if r.pick is None:
        print("no shape meets the goal")
    else:
        e = r.pick.est
        print(f"pick: {r.pick.shape.name} ({e.lut4:.0f} LUT4, {e.ff} FF, "
              f"{e.fmax_mhz:.1f} MHz, {e.throughput:.2f} blocks/us)")


if __name__ == "__main__":
    main()
