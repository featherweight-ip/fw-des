"""Print a synthesis-algorithms-plan.md §2.4 row from the syn-algo flow.

    dfm run -f -j 4 syn-algo          # -f: lowering runs, so it is timed
    python syn/qor_table.py [--step P0] [--note "..."] [--fixoff]

Reads each syn-algo-<design>-pnr's pnr.json (the Results task's input; the
median over seeds is computed as Results does) and dfm's trace
(rundir/log/org.fwip.des.trace.json), which holds only the last dfm run. Lowering times (Elaborate + EmitSV, wall seconds) of the tasks
that ran are merged into rundir/syn-algo-times.json, so a later run that
finds them cached keeps the last measured time. A time from a run where the
task was cached is not used.

Prints the §2.4 row (rpc1, rpc1-opt, rpc4, rpc0: LUT4 / FF / Fmax at speed 6
and 8, median of the seeds), then a detail table of every design. Its LUT4a
column is yosys's LUT4 under area-only mapping (-nowidelut, plan A2.2), read
from a cache in each synth rundir; --area [-j N] runs yosys where it is missing
(~1 min rpc1; rpc0 is long). Judge an optimizer pass's area on LUT4a.

    python syn/qor_table.py --bisect rpc1 [--k 8] [--budget 60]

finds the first optimizer pass that breaks a design (plan A0c): it lowers
rundir/org.fwip.des.rtl-elab-<design> with the optimizer on, and for each
process netlist bisects the pass limit (zuspec-synth equiv.first_bad_pass:
each prefix of passes is checked against the lowered netlist for --k cycles
from reset). Prints one line per netlist; exit status 1 when a pass breaks
one.
"""
import argparse
import json
import os
import statistics
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNDIR = os.path.join(ROOT, "rundir")
TRACE = os.path.join(RUNDIR, "log", "org.fwip.des.trace.json")
TIMES = os.path.join(RUNDIR, "syn-algo-times.json")
PFX = "org.fwip.des."

ROW = ["rpc1", "rpc1-opt", "rpc4", "rpc0"]
CORPUS = ["rpc1", "rpc1-opt", "rpc2", "rpc4", "rpc4-opt", "rpc8", "rpc0", "rpc0-opt", "q1-iter",
          "rpc0-sdc9", "rpc0-sdc13", "rpc0-sdc22", "rpc0-pl", "rpc0-pl-rt", "rpc0-pl22", "rpc0-pl9",
          "rpc0-pl9-inskid", "rpc0-pl9-skid", "rpc0-pl9-skid-valid",
          "rpc0-pl9-skid-s4-9"]
FIXES = ["1a", "1b", "2", "3a", "3b", "3c"]


def _lower_tasks(design):
    """(elab, emit) dfm task names that lower a corpus design, or None."""
    if not design.startswith("rpc"):
        return None
    base = design.split("-")[0]
    return f"rtl-elab-{base}", f"rtl-emit-{design}"


def _merge_times():
    times = {}
    if os.path.exists(TIMES):
        with open(TIMES) as fp:
            times = json.load(fp)
    if not os.path.exists(TRACE):
        return times
    try:
        with open(TRACE) as fp:
            d = json.load(fp)
    except ValueError:      # dfm writes the trace when its run ends
        return times
    ev = d["traceEvents"] if isinstance(d, dict) else d
    begin = {}
    for e in ev:
        if e.get("cat") != "task" or not e.get("name", "").startswith(PFX):
            continue
        n = e["name"][len(PFX):]
        if e["ph"] == "B":
            begin[n] = e["ts"]
        elif e["ph"] == "E" and n in begin and (e.get("args") or {}).get("changed"):
            times[n] = (e["ts"] - begin[n]) / 1e6
    with open(TIMES, "w") as fp:
        json.dump(times, fp, indent=2, sort_keys=True)
    return times


def _results(designs):
    """{design: {speed: row}} from each syn-algo-<d>-pnr's pnr.json (the
    Results task's input), so a partial run still prints."""
    out = {}
    for d in designs:
        task = "syn-q1-iter-pnr" if d == "q1-iter" else f"syn-algo-{d}-pnr"
        f = os.path.join(RUNDIR, PFX + task, "pnr.json")
        if not os.path.exists(f):
            continue
        with open(f) as fp:
            p = json.load(fp)
        for sp in sorted({r["speed"] for r in p["runs"]}):
            fm = [r["fmax_mhz"] for r in p["runs"] if r["speed"] == sp and r.get("fmax_mhz")]
            out.setdefault(d, {})[sp] = {"cpb": p.get("cpb"), **p["cells"],
                                         "fmax_med": statistics.median(fm) if fm else None}
    return out


def _synth_dir(d):
    task = "syn-q1-iter-synth" if d == "q1-iter" else f"syn-algo-{d}-synth"
    return os.path.join(RUNDIR, PFX + task)


def _area_one(d, run=False):
    """LUT4 of *d*'s synth input under area-only mapping (synth_lattice
    -nowidelut; plan A2.2), or None. The default mapping's LUT4 is depth-driven
    and swings +-130 on rpc1 from dead-logic edits. Cached in the synth rundir's
    stat_area.json, keyed by the md5 of its sv2v.v; *run* runs yosys (~1 min
    rpc1) when the cache is missing or stale."""
    import hashlib
    import subprocess
    sd = _synth_dir(d)
    sv, ys = os.path.join(sd, "sv2v.v"), os.path.join(sd, "synth.ys")
    if not (os.path.exists(sv) and os.path.exists(ys)):
        return None
    with open(sv, "rb") as fp:
        md5 = hashlib.md5(fp.read()).hexdigest()
    cache = os.path.join(sd, "stat_area.json")
    if os.path.exists(cache):
        with open(cache) as fp:
            c = json.load(fp)
        if c.get("sv2v_md5") == md5:
            return c["LUT4"]
    if not run:
        return None
    # The flow's own script, with the area-only mapping and only a stat.
    cmds = []
    with open(ys) as fp:
        for ln in fp:
            ln = ln.strip()
            if ln.startswith("read_"):
                cmds.append(ln)
            elif ln.startswith("synth_lattice"):
                cmds.append(ln + " -nowidelut")
    sj = os.path.join(sd, "stat_area.stat.json")
    cmds.append(f"tee -q -o {sj} stat -json")
    subprocess.run(["yosys", "-q", "-p", "; ".join(cmds)], check=True,
                   stdout=subprocess.DEVNULL)
    with open(sj) as fp:
        mods = json.load(fp)["modules"]
    by = {}
    for m in mods.values():
        for t, n in m.get("num_cells_by_type", {}).items():
            by[t] = by.get(t, 0) + n
    with open(cache, "w") as fp:
        json.dump({"sv2v_md5": md5, "LUT4": by.get("LUT4", 0), "cells": by}, fp,
                  indent=2, sort_keys=True)
    return by.get("LUT4", 0)


def _area(designs, run=False, jobs=4):
    """{design: area-only LUT4} (see _area_one); runs yosys *jobs* at a time."""
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(jobs) as ex:
        vals = list(ex.map(lambda d: _area_one(d, run), designs))
    return {d: v for d, v in zip(designs, vals) if v is not None}


def _lower_time(times, design):
    t = _lower_tasks(design)
    if t is None or any(n not in times for n in t):
        return None
    return sum(times[n] for n in t)


def _fmax(r):
    return f"{r['fmax_med']:.1f}" if r and r.get("fmax_med") else "-"


def _cells(res, d):
    sp = res.get(d, {})
    r = sp.get(6) or sp.get(8)
    if not r or "LUT4" not in r:
        return "-"
    return f"{r['LUT4']}/{r['FF']}/{_fmax(sp.get(6))}/{_fmax(sp.get(8))}"


def _secs(t):
    return "-" if t is None else f"{t:.1f}"


def bisect(design, k=8, budget_s=None):
    """Each (netlist name, BadPass or None) of *design*'s run lowering."""
    import copy
    import tempfile
    import zuspec.ir.core as ir
    from zuspec.ir.core.deserializer import IRDeserializer
    import zuspec.synth.passes.run_lower as rl
    from zuspec.synth.proc import equiv
    from fw.hdl.fe.sv.emit import emit_sv

    base = os.path.join(RUNDIR, f"{PFX}rtl-elab-{design}")
    with open(os.path.join(base, "design.json")) as f:
        meta = json.load(f)
    d = IRDeserializer()
    d.auto_register(ir)
    with open(os.path.join(base, meta["ir"])) as f:
        ctx, _ = d.deserialize(f.read())
    # each netlist as lowered, with the options optimize() ran with
    got, orig = [], rl.optimize

    def spy(nl, opts=None):
        got.append((copy.deepcopy(nl), opts))
        return orig(nl, opts)
    rl.optimize = spy
    try:
        with tempfile.TemporaryDirectory() as td:
            emit_sv(ctx, meta["top"], td, run_optimize=True,
                    run_optimize_budget_s=budget_s)
    finally:
        rl.optimize = orig
    return [(nl.name, equiv.first_bad_pass(lambda nl=nl: copy.deepcopy(nl), opts, k))
            for nl, opts in got]


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--bisect", metavar="DESIGN",
                    help="find the first optimizer pass that breaks DESIGN")
    ap.add_argument("--k", type=int, default=8, help="--bisect: cycles checked")
    ap.add_argument("--budget", type=float, default=None,
                    help="--bisect: optimizer budget, seconds (rpc0 needs one)")
    ap.add_argument("--step", default="?")
    ap.add_argument("--note", default="")
    ap.add_argument("--leu", default="L ? / U ? / E ?")
    ap.add_argument("--fixoff", action="store_true",
                    help="also print one row per Q3 fix off (syn-algo-fixoff)")
    ap.add_argument("--area", action="store_true",
                    help="run yosys -nowidelut where the LUT4a cache is missing (~1 min each)")
    ap.add_argument("-j", type=int, default=4, help="--area: yosys runs at a time")
    a = ap.parse_args(argv)
    if a.bisect:
        rc = 0
        for name, bad in bisect(a.bisect, a.k, a.budget):
            print(f"{name}: " + (bad.describe() if bad else "no pass breaks it"))
            rc |= bad is not None
        return rc

    times = _merge_times()
    res = _results(CORPUS)
    fixd = [f"rpc1-no{f}" for f in FIXES] + [f"rpc1-no{f}-opt" for f in FIXES]
    fix = _results(fixd) if a.fixoff else {}
    area = _area(CORPUS + (fixd if a.fixoff else []), a.area, a.j)

    tl = ", ".join(f"{d} {_secs(_lower_time(times, d))}" for d in ROW)
    print("| step | " + " | ".join(ROW) + " | lowering s | L/U/E | note |")
    print("|---" * (len(ROW) + 4) + "|")
    print(f"| {a.step} | " + " | ".join(_cells(res, d) for d in ROW)
          + f" | {tl} | {a.leu} | {a.note} |")
    for f in FIXES if a.fixoff else []:
        d = f"rpc1-no{f}"
        print(f"| {a.step} fix {f} off | {_cells(fix, d)} | - | - | - "
              f"| {d} {_secs(_lower_time(times, d))} | | |")

    print()
    print("cells: LUT4/FF/Fmax MHz speed 6/speed 8 (median of seeds)")
    print("LUT4a: yosys LUT4 under area-only mapping (synth_lattice -nowidelut; --area runs it)")
    print()
    print("| design | LUT4 | LUT4a | FF | CCU2C | Fmax s6 | Fmax s8 | cpb | lowering s |")
    print("|---|---|---|---|---|---|---|---|---|")
    for src in (res, fix):
        for d in sorted(src):
            sp = src[d]
            r = sp.get(6) or sp.get(8) or {}
            print(f"| {d} | {r.get('LUT4', '-')} | {area.get(d, '-')} | {r.get('FF', '-')} "
                  f"| {r.get('CCU2C', '-')} "
                  f"| {_fmax(sp.get(6))} | {_fmax(sp.get(8))} | {r.get('cpb', '')} "
                  f"| {_secs(_lower_time(times, d))} |")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
