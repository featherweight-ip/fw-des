"""Time the shared netlist analyses on a DES netlist (plan A1).

    python syn/analysis_time.py [--design rpc1] [--opt] [--budget 60] [-v]

Captures the run netlist(s) of the design (``syn/solve_cones.py``
``capture_netlists``), builds a fresh ``AnalysisManager`` seeded from the
netlist's facts, and asks ``union`` and ``bit_count`` for every subterm of
every register next-state, wire and output. Prints the term count, the
time, the facts used as seeds, and each register whose analysed value
needs fewer bits than its width (the round index of a DES core: [0,15], 4).
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from solve_cones import capture_netlists  # noqa: E402


def _subterms(roots):
    out, st, seen = [], list(roots), set()
    while st:
        x = st.pop()
        if x in seen:
            continue
        seen.add(x)
        out.append(x)
        st.extend(x.args)
    return out


def analyse(nl, verbose=False):
    from zuspec.synth.proc import term as T
    from zuspec.synth.opt.analysis import AnalysisManager

    roots = ([r.next for r in nl.regs] + [t for _, t in nl.wires]
             + [t for _, t in nl.outputs])
    terms = _subterms(roots)
    t0 = time.perf_counter()
    am = AnalysisManager(nl)
    seeds = am.seeds()
    for t in terms:
        am.union.get(t)
        am.bit_count.get(t)
    dt = time.perf_counter() - t0
    facts = [f for f in getattr(nl, "facts", ()) if f.kind in ("range", "codes")]
    print(f"  regs={len(nl.regs)} terms={len(terms)} analyses={dt:.3f}s "
          f"range/codes facts={len(facts)} seeds={len(seeds)}")
    for f in facts:
        print(f"    fact {f.kind} {f.key} {f.payload} {f.status}")
    narrow = []
    for r in nl.regs:
        v = T.var(r.name, r.w)
        bc = am.bit_count.get(v)
        if bc < r.w:
            narrow.append((r.name, r.w, am.intervals.get(v), am.known_bits.get(v), bc))
    for n, w, iv, kb, bc in narrow if verbose else narrow[:20]:
        print(f"    reg {n} w={w} interval={iv} bits={bc} known=({kb[0]:#x},{kb[1]:#x})")
    if len(narrow) > 20 and not verbose:
        print(f"    ... {len(narrow) - 20} more narrow regs")
    return dt, len(terms), narrow


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--design", default="rpc1")
    ap.add_argument("--opt", action="store_true")
    ap.add_argument("--budget", type=float, default=None)
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    t0 = time.perf_counter()
    nls = capture_netlists(a.design, a.opt, budget_s=a.budget)
    print(f"{a.design}{'-opt' if a.opt else ''}: {len(nls)} netlist(s), "
          f"capture {time.perf_counter() - t0:.1f}s")
    for i, nl in enumerate(nls):
        print(f" netlist {i} ({getattr(nl, 'name', '?')})")
        analyse(nl, a.v)


if __name__ == "__main__":
    main()
