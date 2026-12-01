"""Golden record of the optimizer's output, for Z1d (synthesis-algorithms-plan.md).

Each Z1d move must leave the optimizer's output unchanged. This records,
and with --check compares:

- fuzz: for gen_proc seeds (tests/gen/procs.py, DES features off and on),
  lower + optimize; the md5 of the emitted Verilog, of the report lines
  and of the optimization IR tables (fsms, ports, facts), which must name
  only live signals (Netlist.check_tables, Z1d.4);
- corpus: the md5 of every rtl-emit SV file under rundir/ (run
  `dfm run -f -j 4 rtl-eq` first, so they are current).

    python syn/opt_golden.py [--seeds N] [--out F]          # record
    python syn/opt_golden.py --check [--seeds N] [--out F]  # compare
"""
from __future__ import annotations

import argparse
import glob
import hashlib
import json
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "packages/zuspec-synth/tests"))


def _md5(s: str) -> str:
    return hashlib.md5(s.encode()).hexdigest()


def _tables(nl) -> str:
    return repr((nl.fsms, nl.ports, nl.facts))


def fuzz(seeds: int) -> dict:
    from gen.procs import gen_proc
    from zuspec.synth.proc import sched
    from zuspec.synth.proc.emit import emit_verilog
    from zuspec.synth.proc.lower import lower, optimize
    out = {}
    for des in (False, True):
        for s in range(seeds):
            d = gen_proc(random.Random(s), des=des).design
            nl = optimize(lower(sched.schedule(d)))
            bad = nl.check_tables()
            assert not bad, f"seed {s} des={des}: stale tables {bad}"
            out[f"{s}{'d' if des else ''}"] = [
                _md5(emit_verilog(nl)), _md5("\n".join(nl.report)), _md5(_tables(nl))]
    return out


def corpus() -> dict:
    files = sorted(glob.glob(os.path.join(ROOT, "rundir/org.fwip.des.rtl-emit-*/*.sv")))
    return {os.path.relpath(f, ROOT): hashlib.md5(open(f, "rb").read()).hexdigest()
            for f in files}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=100)
    ap.add_argument("--out", default=os.path.join(ROOT, "rundir/z1d_golden.json"))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    got = {"fuzz": fuzz(a.seeds), "corpus": corpus()}
    if not a.check:
        with open(a.out, "w") as f:
            json.dump(got, f, indent=1, sort_keys=True)
        print(f"recorded {len(got['fuzz'])} fuzz cases, {len(got['corpus'])} corpus files"
              f" -> {a.out}")
        return 0
    want = json.load(open(a.out))
    bad = 0
    for part in ("fuzz", "corpus"):
        for k in sorted(set(want[part]) | set(got[part])):
            if want[part].get(k) != got[part].get(k):
                bad += 1
                print(f"DIFF {part} {k}: {want[part].get(k)} -> {got[part].get(k)}")
    print(f"{'OK' if not bad else 'FAIL'}: {len(got['fuzz'])} fuzz cases, "
          f"{len(got['corpus'])} corpus files, {bad} differ")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
