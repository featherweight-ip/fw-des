"""Optimizer time and emitted-SV hash of a DES design per SAT backend (V1b).

    direnv exec . python syn/sat_backend.py --design rpc1 [--backend pysat dv-solve]

Each backend runs in its own process with ZS_SAT_SOLVER set (seqcorr and
obsmerge read it when LowerOptions.sat_solver is unset). Needs
rundir/org.fwip.des.rtl-elab-<design> (see solve_cones.py).
"""
import argparse
import glob
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(__file__))


def one(design: str) -> dict:
    import zuspec.ir.core as ir
    from zuspec.ir.core.deserializer import IRDeserializer
    import zuspec.synth.passes.run_lower as rl
    from fw.hdl.fe.sv.emit import emit_sv
    from solve_cones import RUNDIR

    base = os.path.join(RUNDIR, f"org.fwip.des.rtl-elab-{design}")
    with open(os.path.join(base, "design.json")) as f:
        meta = json.load(f)
    d = IRDeserializer()
    d.auto_register(ir)
    with open(os.path.join(base, meta["ir"])) as f:
        ctx, _ = d.deserialize(f.read())
    t_opt = [0.0]
    sat = []
    orig = rl.optimize

    def spy(*a, **kw):
        t0 = time.perf_counter()
        nl = orig(*a, **kw)
        t_opt[0] += time.perf_counter() - t0
        sat.extend(l for l in nl.report if l.startswith(("seqcorr", "obsmerge")))
        return nl
    rl.optimize = spy
    h = hashlib.sha256()
    t0 = time.perf_counter()
    with tempfile.TemporaryDirectory() as td:
        emit_sv(ctx, meta["top"], td, run_optimize=True)
        for p in sorted(glob.glob(os.path.join(td, "**", "*.sv"), recursive=True)):
            with open(p, "rb") as f:
                h.update(f.read())
    return {"optimize_s": round(t_opt[0], 2), "emit_s": round(time.perf_counter() - t0, 2),
            "sv_sha256": h.hexdigest()[:16], "sat": sat[:2]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc1")
    ap.add_argument("--backend", nargs="+", default=["pysat", "dv-solve"])
    ap.add_argument("--one", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--timeout", type=float, default=1800)
    a = ap.parse_args()
    if a.one:
        print(json.dumps(one(a.design)))
        return
    for b in a.backend:
        env = dict(os.environ, ZS_SAT_SOLVER=b)
        try:
            r = subprocess.run([sys.executable, __file__, "--one", "--design", a.design],
                               env=env, capture_output=True, text=True, timeout=a.timeout)
            res = json.loads(r.stdout.strip().splitlines()[-1]) if r.returncode == 0 else \
                {"error": r.stderr.strip().splitlines()[-1:]}
        except subprocess.TimeoutExpired:
            res = {"error": f"timeout {a.timeout} s"}
        print(f"{a.design} {b}: {json.dumps(res)}", flush=True)


if __name__ == "__main__":
    main()
