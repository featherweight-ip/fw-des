"""Profile the run() optimizer on a DES netlist (plan A6a).

    python syn/profile_opt.py --design rpc4 [--budget 540] [--top 25]

Runs ``capture_netlists(design, opt=True, budget_s=...)`` (lowering +
``optimize``) under cProfile, after timing a plain lowering
(``opt=False``) so the optimizer's share can be read off. Writes the
pstats to rundir/a6a_<design>.prof, the top functions by cumulative and
own time to rundir/a6a_<design>.txt, and the per-pass log to
rundir/a6a_<design>.passes.jsonl (``ZSP_PASS_LOG``).
"""
import argparse
import cProfile
import io
import os
import pstats
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from solve_cones import capture_netlists, RUNDIR  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc4")
    ap.add_argument("--budget", type=float, default=None)
    ap.add_argument("--top", type=int, default=25)
    a = ap.parse_args()
    stem = os.path.join(RUNDIR, f"a6a_{a.design}")
    passlog = stem + ".passes.jsonl"
    if os.path.exists(passlog):
        os.remove(passlog)

    t0 = time.perf_counter()
    capture_netlists(a.design, False)
    t_lower = time.perf_counter() - t0

    os.environ["ZSP_PASS_LOG"] = passlog
    prof = cProfile.Profile()
    t0 = time.perf_counter()
    prof.enable()
    try:
        capture_netlists(a.design, True, budget_s=a.budget)
    finally:
        prof.disable()
    t_opt = time.perf_counter() - t0
    prof.dump_stats(stem + ".prof")

    out = io.StringIO()
    out.write(f"{a.design}: lower {t_lower:.1f}s, lower+optimize (profiled) "
              f"{t_opt:.1f}s, budget {a.budget}\n")
    for key in ("cumulative", "tottime"):
        out.write(f"\n=== top {a.top} by {key} ===\n")
        pstats.Stats(prof, stream=out).strip_dirs().sort_stats(key).print_stats(a.top)
    with open(stem + ".txt", "w") as f:
        f.write(out.getvalue())
    print(out.getvalue().splitlines()[0])
    print(f"wrote {stem}.prof, {stem}.txt, {passlog}")


if __name__ == "__main__":
    main()
