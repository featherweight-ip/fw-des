"""Back-test the ECP5 delay model against nextpnr (plan B1.4).

    python syn/b1_backtest.py [--model ecp5-s6] [--speed 6] [--wire-scale 1.0]
                              [--designs rpc1,rpc1-opt,...] [-v]

For each design view, captures the run netlist (``syn/solve_cones.py``
``capture_netlists``), runs ``zuspec.synth.proc.timing.analyze`` with the
model, and compares its worst register-to-register arrival with the median
reg-to-reg critical path nextpnr reports at the same speed over the seeds
in rundir/org.fwip.des.syn-algo-<view>-pnr. Netlist inputs come straight
from the pins, which nextpnr does not time, so inputs are given an arrival
of -inf (pin paths dropped). Netlist outputs feed the wrapper's ``rsp``
registers, so an output endpoint gets wire + setup like a register.
A view is ``<design>[-<fix>..][-opt]``, e.g. rpc1-no3c-opt.
"""
import argparse
import glob
import json
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from solve_cones import RUNDIR, capture_netlists  # noqa: E402

DEFAULT = "rpc1,rpc1-opt,rpc1-no3c-opt,rpc2,rpc4,rpc4-opt,rpc8"


def _view(v):
    parts = v.split("-")
    opt = parts[-1] == "opt"
    if opt:
        parts = parts[:-1]
    fix = tuple(p[2:] for p in parts[1:] if p.startswith("no"))
    return parts[0], opt, fix


def pnr_ns(view, speed):
    """Median, min, max of nextpnr's reg-to-reg critical path (ns)."""
    vals = []
    for f in sorted(glob.glob(os.path.join(
            RUNDIR, f"org.fwip.des.syn-algo-{view}-pnr", f"s{speed}_seed*.report.json"))):
        with open(f) as fp:
            r = json.load(fp)
        for cp in r.get("critical_paths", []):
            if cp["from"].startswith("posedge") and cp["to"].startswith("posedge"):
                vals.append(sum(s["delay"] for s in cp["path"]))
                break
    return (statistics.median(vals), min(vals), max(vals)) if vals else None


_NLS = {}


def model_ns(view, model, verbose=False):
    from zuspec.synth.proc.timing import analyze, NEG
    if view not in _NLS:
        d, opt, fix = _view(view)
        _NLS[view] = capture_netlists(d, opt, fix_off=fix)
    nls = _NLS[view]
    worst, where = None, None
    for nl in nls:
        rep = analyze(nl, model, input_delay=NEG)
        for e in rep.registers:
            a = e.arrival + (model.wire + model.setup if e.kind == "out" else 0.0)
            if a > -1e30 and (worst is None or a > worst):
                worst, where = a, e
    if verbose and where is not None:
        print(f"  {view}: {where.kind} {where.name} from {where.start}, "
              f"{len(where.path)} steps")
        for s in where.path:
            print(f"    {s}")
    return (worst * rep.scale if worst is not None else None), where


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--model", default="ecp5-s6")
    ap.add_argument("--speed", type=int, default=6)
    ap.add_argument("--wire-scale", type=float, default=1.0,
                    help="multiply the model's per-net wire delay")
    ap.add_argument("--designs", default=DEFAULT)
    ap.add_argument("--try", dest="tries", action="append", default=[],
                    help="also run with model fields changed, e.g. lut_k=3,wire=900")
    ap.add_argument("--merge-max", type=int, action="append", default=[],
                    help="also run with timing.MERGE_MAX (cone support cut) at this value")
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    from zuspec.synth.proc.delay import DelayModel
    m = DelayModel.load(a.model)
    if a.wire_scale != 1.0:
        m = m.with_(wire=m.wire * a.wire_scale)
    table(a, m)
    for t in a.tries:
        kw = {k: type(getattr(m, k))(float(v)) for k, v in (x.split("=") for x in t.split(","))}
        print(f"\n--try {t}")
        table(a, m.with_(**kw))
    import zuspec.synth.proc.timing as tm
    for mm in a.merge_max:
        tm.MERGE_MAX = mm
        print(f"\n--merge-max {mm}")
        table(a, m)


def table(a, m):
    print(f"model {a.model} (wire {m.wire:.0f}, lut_k {m.lut_k}), nextpnr speed {a.speed}")
    print(f"| view | model ns | nextpnr ns (median, min-max) | error % | model endpoint |")
    print(f"|---|---:|---:|---:|---|")
    errs = []
    for v in a.designs.split(","):
        p = pnr_ns(v, a.speed)
        mn, e = model_ns(v, m, a.v)
        if p is None or mn is None:
            print(f"| {v} | {mn} | {p} | - | - |")
            continue
        err = 100.0 * (mn - p[0]) / p[0]
        errs.append(err)
        ep = f"{e.kind} {e.name}" if e else "-"
        print(f"| {v} | {mn:.2f} | {p[0]:.2f} ({p[1]:.2f}-{p[2]:.2f}) | {err:+.1f} | {ep} |")
    if errs:
        print(f"mean error {statistics.mean(errs):+.1f}%, "
              f"max |error| {max(abs(x) for x in errs):.1f}%")


if __name__ == "__main__":
    main()
