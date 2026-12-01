"""D1.1: estimate each DES shape without place-and-route; compare with pnr.

    python syn/d1_estimate.py [--views rpc1,rpc4,...] [--no-opt] [--budget s]
                              [--json out.json]

Each view is lowered in-process from its rtl-elab (as EmitSV would, with the
view's flow.yaml options), and the netlist the lowering projects (after
optimize and retime) is costed by zuspec.synth.proc.shape.estimate on
ecp5-s6. Pin paths are left out (input_delay -inf), as nextpnr reports;
inreg_mhz has them, from registered inputs (Q5's 'registered').
Compare with the pnr rows of syn/qor_table.py.
"""
import argparse
import json
import os
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from solve_cones import RUNDIR  # noqa: E402

PL = "0:fw_ii=1;0.0:fw_unroll"
# view -> (elab design, EmitSV options, cycles per block)
VIEWS = {
    "rpc0": ("rpc0", {}, 2),
    "rpc1": ("rpc1", {}, 17),
    "rpc2": ("rpc2", {}, 9),
    "rpc4": ("rpc4", {}, 5),
    "rpc8": ("rpc8", {}, 3),
    "rpc0-pl9-skid": ("rpc0", dict(run_engine="as-written",
                                   run_loop_attrs="0:fw_ii=1,fw_in=skid,fw_out=skid;0.0:fw_unroll",
                                   run_timing_model="ecp5-s6", run_timing_period_ns=9), 1),
    "rpc0-pl9": ("rpc0", dict(run_engine="as-written", run_loop_attrs=PL,
                              run_timing_model="ecp5-s6", run_timing_period_ns=9), 1),
    "rpc0-pl22": ("rpc0", dict(run_engine="as-written", run_loop_attrs=PL,
                               run_timing_model="ecp5-s6", run_timing_period_ns=22), 1),
    "rpc0-pl-rt": ("rpc0", dict(run_engine="as-written",
                                run_loop_attrs="0:fw_ii=1,fw_latency=4;0.0:fw_unroll",
                                run_retime=True), 1),
}


def capture(view, opt=True, budget_s=None):
    """(final netlist, seconds) of *view* lowered in-process."""
    import zuspec.ir.core as ir
    from zuspec.ir.core.deserializer import IRDeserializer
    import zuspec.synth.passes.run_lower as rl
    from fw.hdl.fe.sv.emit import emit_sv
    design, kw, _ = VIEWS[view]
    base = os.path.join(RUNDIR, f"org.fwip.des.rtl-elab-{design}")
    meta = json.load(open(os.path.join(base, "design.json")))
    d = IRDeserializer()
    d.auto_register(ir)
    ctx, _ = d.deserialize(open(os.path.join(base, meta["ir"])).read())
    got = []
    orig = rl.project

    def spy(t, b, td, nl):
        got.append(nl)
        return orig(t, b, td, nl)
    rl.project = spy
    kw = dict(kw, run_optimize=opt)
    if budget_s is not None:
        kw["run_optimize_budget_s"] = budget_s
    t0 = time.time()
    try:
        with tempfile.TemporaryDirectory() as td:
            emit_sv(ctx, meta["top"], td, **kw)
    finally:
        rl.project = orig
    return got[-1], time.time() - t0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--views", default=",".join(VIEWS))
    ap.add_argument("--no-opt", action="store_true")
    ap.add_argument("--budget", type=float, default=None)
    ap.add_argument("--json", default=None)
    a = ap.parse_args()
    from zuspec.synth.proc.delay import DelayModel
    from zuspec.synth.proc.shape import Shape, estimate
    m = DelayModel.load("ecp5-s6")
    out = {}
    for v in a.views.split(","):
        nl, secs = capture(v, not a.no_opt, a.budget)
        e = estimate(nl, m, Shape(name=v, cycles=VIEWS[v][2]), input_delay=float("-inf"))
        reg = estimate(nl, m).period_ns          # inputs registered outside
        out[v] = dict(lut4=e.lut4, ff=e.ff, period_ns=e.period_ns, mhz=round(e.fmax_mhz, 1),
                      inreg_mhz=round(1000.0 / reg, 1),
                      rate=e.rate, tput=round(e.throughput, 2), secs=round(secs, 1),
                      worst=e.worst, by_op={k: round(x) for k, x in e.by_op.items()})
        print(v, json.dumps(out[v]), flush=True)
    if a.json:
        json.dump(out, open(a.json, "w"), indent=1)


if __name__ == "__main__":
    main()
