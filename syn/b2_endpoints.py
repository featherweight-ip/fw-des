"""Does the timing report's worst path match nextpnr's endpoints? (plan B2.3)

    python syn/b2_endpoints.py [--model ecp5-s6] [--speed 6] [--designs rpc1,rpc2,rpc4,rpc8]

For each design view, the worst endpoints of ``proc.timing.analyze`` (pins
dropped, as in ``syn/b1_backtest.py``) against nextpnr's reg-to-reg critical
path per seed in rundir/org.fwip.des.syn-algo-<view>-pnr. nextpnr's cells
are mapped back to register names: ``u_low.u_des.<reg>_TRELLIS_FF_Q[_n]``
is register <reg>. A flop yosys named after a top pin (``rsp_TRELLIS_FF_Q_n``)
is the register that drives that pin: the top fw_des_rtl only renames
fw_des's pins (``rsp`` is ``rsp_data``), and the emitted SV assigns
``rsp_data = {run_lr[56], ...}``, so it maps to register run_lr (read from
the synth's sv2v.v). Prints, per seed, nextpnr's start -> end, and
the rank of that end (and of that start -> end pair) in the model's list.
"""
import argparse
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from b1_backtest import _NLS, model_ns  # noqa: E402
from solve_cones import RUNDIR  # noqa: E402

_FF = re.compile(r"_TRELLIS_FF_Q(_\d+)?$")


# top pin of fw_des_rtl -> fw_des pin (src/rtl/fw_des_rtl.sv)
_PIN = {"rsp": "rsp_data", "rsp_valid": "rsp_valid", "req_ready": "req_ready"}


def pin_regs(view):
    """Top pin -> the one register its fw_des output reads, from sv2v.v."""
    f = os.path.join(RUNDIR, f"org.fwip.des.syn-algo-{view}-synth", "sv2v.v")
    out = {}
    if not os.path.exists(f):
        return out
    with open(f) as fp:
        sv = fp.read()
    for top, pin in _PIN.items():
        m = re.search(r"\b%s\s*=\s*([^;]*);" % pin, sv)
        if m:
            ids = set(re.findall(r"\b([A-Za-z_]\w*)\b(?!\s*\()", re.sub(r"\[[^]]*\]", "", m.group(1))))
            if len(ids) == 1:
                out[top] = ids.pop()
    return out


def _reg(cell, pins=None):
    """A nextpnr FF cell -> ('reg', name) in the netlist, or ('out', cell)
    for a flop not mapped to one, or None for a cell not a flop."""
    if not _FF.search(cell):
        return None
    n = _FF.sub("", cell)
    if n.startswith("u_low.u_des."):
        return ("reg", n[len("u_low.u_des."):])
    if pins and n in pins:
        return ("reg", pins[n])
    return ("out", n)


def pnr_paths(view, speed):
    out = []
    pins = pin_regs(view)
    for f in sorted(glob.glob(os.path.join(
            RUNDIR, f"org.fwip.des.syn-algo-{view}-pnr", f"s{speed}_seed*.report.json"))):
        seed = re.search(r"seed(\d+)", f).group(1)
        with open(f) as fp:
            r = json.load(fp)
        for cp in r.get("critical_paths", []):
            if cp["from"].startswith("posedge") and cp["to"].startswith("posedge"):
                p = cp["path"]
                out.append((seed, _reg(p[0]["from"]["cell"], pins),
                            _reg(p[-1]["to"]["cell"], pins),
                            sum(s["delay"] for s in p)))
                break
    return out


def model_eps(view, model):
    from zuspec.synth.proc.timing import analyze, NEG
    model_ns(view, model)                       # captures the netlists
    eps = []
    for nl in _NLS[view]:
        rep = analyze(nl, model, input_delay=NEG)
        for e in rep.registers:
            a = e.arrival + (model.wire + model.setup if e.kind == "out" else 0.0)
            if a > -1e30:
                eps.append((a * rep.scale, e))
    eps.sort(key=lambda x: -x[0])
    return eps


def _rank(eps, end, start=None):
    k = 0
    seen = set()
    for _, e in eps:
        key = (e.kind, e.name if e.kind == "reg" else "")
        if key in seen:
            continue
        seen.add(key)
        k += 1
        if end and e.kind == end[0] and (e.kind == "out" or e.name == end[1]) \
                and (start is None or e.start == start[1]):
            return k
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--model", default="ecp5-s6")
    ap.add_argument("--speed", type=int, default=6)
    ap.add_argument("--designs", default="rpc1,rpc2,rpc4,rpc8")
    a = ap.parse_args()
    from zuspec.synth.proc.delay import DelayModel
    m = DelayModel.load(a.model)
    print("| view | model worst (ns) | model end <- start | seed | nextpnr (ns) "
          "| nextpnr end <- start | end rank | end+start rank |")
    print("|---|---|---|---|---|---|---|---|")
    for v in a.designs.split(","):
        eps = model_eps(v, m)
        w = eps[0] if eps else None
        ws = (f"{w[1].kind} {w[1].name} <- {w[1].start}" if w else "-")
        for seed, s, e, ns in pnr_paths(v, a.speed):
            pe = f"{e[0]} {e[1]}" if e else "?"
            ps = s[1] if s else "?"
            print(f"| {v} | {w[0]:.2f} | {ws} | {seed} | {ns:.2f} | {pe} <- {ps} "
                  f"| {_rank(eps, e) or '-'} | {_rank(eps, e, s) or '-'} |")


if __name__ == "__main__":
    main()
