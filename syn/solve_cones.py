"""Check every next-state cone of a lowered DES netlist on dv-solve (plan V1a).

    dfm run rtl-elab-rpc1                       # once: the elaborated IR
    python syn/solve_cones.py [--design rpc1] [--opt] [--timeout 60] [-v]

Loads rundir/org.fwip.des.rtl-elab-<design>/design.json, runs the SV
emission into a temp dir with the run lowering's netlist captured (after
``optimize`` with --opt), then checks each register's next-state cone with
``zuspec.synth.solve.netlist.check_cone``. Prints one line per cone with -v,
then count, sat/unsat/unknown, total and max seconds.
"""
import argparse
import json
import os
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNDIR = os.path.join(ROOT, "rundir")


def capture_netlists(design: str, opt: bool, elab: str = None, budget_s: float = None,
                     fix_off=()):
    """The run netlists of *design* (rundir/org.fwip.des.rtl-elab-<design>,
    or the elab task dir *elab*), after ``optimize`` when *opt* (stopped
    after *budget_s* seconds when given), with the Q3 fixes *fix_off* off."""
    import zuspec.ir.core as ir
    from zuspec.ir.core.deserializer import IRDeserializer
    import zuspec.synth.passes.run_lower as rl
    from fw.hdl.fe.sv.emit import emit_sv

    base = os.path.join(RUNDIR, elab or f"org.fwip.des.rtl-elab-{design}")
    with open(os.path.join(base, "design.json")) as f:
        meta = json.load(f)
    d = IRDeserializer()
    d.auto_register(ir)
    with open(os.path.join(base, meta["ir"])) as f:
        ctx, _ = d.deserialize(f.read())
    got = []
    hook = "optimize" if opt else "lower"
    orig = getattr(rl, hook)

    def spy(*a, **kw):
        nl = orig(*a, **kw)
        got.append(nl)
        return nl
    setattr(rl, hook, spy)
    try:
        with tempfile.TemporaryDirectory() as td:
            emit_sv(ctx, meta["top"], td, run_optimize=opt,
                    run_optimize_budget_s=budget_s, run_q3_fix_off=tuple(fix_off))
    finally:
        setattr(rl, hook, orig)
    return got


def _nodes(roots):
    seen, stack = set(), list(roots)
    while stack:
        t = stack.pop()
        if t not in seen:
            seen.add(t)
            stack.extend(t.args)
    return len(seen)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc1")
    ap.add_argument("--opt", action="store_true", help="the netlist after optimize")
    ap.add_argument("--timeout", type=float, default=None, help="budget per cone (s)")
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    from zuspec.synth.solve.netlist import check_cone, next_state_cones

    t0 = time.monotonic()
    nls = capture_netlists(a.design, a.opt)
    t_lower = time.monotonic() - t0
    if not nls:
        sys.exit(f"{a.design}: no run-lowered netlist")
    for nl in nls:
        cones = next_state_cones(nl)
        bits = sum(c.root.w for c in cones)
        nodes = _nodes([c.root for c in cones] + [t for _, t in nl.wires])
        stat = {"sat": 0, "unsat": 0, "unknown": 0}
        times = []
        for c in cones:
            r = check_cone(c, a.timeout)
            stat[r.status] = stat.get(r.status, 0) + 1
            times.append((r.seconds, c.name))
            if a.v:
                print(f"  {c.name:40s} w={c.root.w:3d} wires={len(c.wires):5d} "
                      f"{r.status:7s} {r.seconds:8.3f}s")
        tot = sum(s for s, _ in times)
        mx = max(times) if times else (0.0, "-")
        print(f"{a.design}{'-opt' if a.opt else ''} netlist {nl.name}: "
              f"{len(cones)} cones ({bits} bits), {len(nl.wires)} wires, {nodes} term nodes; "
              f"sat {stat['sat']} unsat {stat['unsat']} unknown {stat['unknown']}; "
              f"total {tot:.2f}s, max {mx[0]:.3f}s ({mx[1]}); lowering {t_lower:.1f}s")


if __name__ == "__main__":
    main()
