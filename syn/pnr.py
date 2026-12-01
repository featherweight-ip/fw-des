"""nextpnr-ecp5 over several speed grades and seeds, for the ECP5 measurement
flow (syn/flow.yaml, ppa-plan.md Q0), and the table that collects them.
Taken from fw-picorv32's syn/pnr.py; adds cycles a block and what follows
from it (Mblocks/s, LUT4 x ns a block) and the block RAM column.

Pnr: input a yosysNetlist (format=json) and its yosysStat from synth.yosys.Synth.
Runs nextpnr-ecp5 once per (speed, seed), in parallel, with --report and
--detailed-timing-report. Output: pnrResult (pnr.json): per run the Fmax of
`clock`, the critical path (cells and nets with their delays) and the
utilization; plus the design's yosys cell counts and its cycles a block (`cpb`).

Results: input every pnrResult. Output: results.json and results.md, one row per
design and speed grade (Fmax min/median/max over the seeds, LUT4/FF/CCU2C/RAM;
at the median Fmax, Mblocks/s and LUT4 x ns a block), and
the critical path of the best seed.
"""
import asyncio
import json
import os
import shutil
import statistics

from dv_flow.mgr import FileSet, SeverityE, TaskDataResult, TaskMarker


def _error(msg):
    return TaskDataResult(status=1, changed=False, output=[],
                          markers=[TaskMarker(msg=msg, severity=SeverityE.Error)])


def _files(input, filetype):
    out = []
    for fs in input.inputs:
        if fs.type == "std.FileSet" and fs.filetype == filetype:
            out += [os.path.join(fs.basedir, f) for f in fs.files]
    return out


def _cells(stat):
    """LUT4 / FF / CCU2C / DP16KD / MULT counts from yosys stat -json."""
    mods = stat.get("modules", {})
    design = stat.get("design") or (next(iter(mods.values())) if mods else {})
    cells = design.get("num_cells_by_type", {})
    ff = sum(n for t, n in cells.items() if t.startswith("TRELLIS_FF"))
    return {
        "LUT4": cells.get("LUT4", 0),
        "FF": ff,
        "CCU2C": cells.get("CCU2C", 0),
        "DPR16X4": cells.get("TRELLIS_DPR16X4", 0),
        "DP16KD": cells.get("DP16KD", 0),
        "MULT18X18D": cells.get("MULT18X18D", 0),
        "cells": design.get("num_cells", 0),
    }


def _crit_path(rep, clock):
    """The critical path for `clock` as [(from, to, type, delay ns, net)]."""
    for cp in rep.get("critical_paths", []):
        if clock in cp.get("from", "") or clock in cp.get("to", ""):
            path = []
            for seg in cp.get("path", []):
                path.append({
                    "type": seg.get("type"),
                    "from": seg.get("from", {}).get("cell"),
                    "to": seg.get("to", {}).get("cell"),
                    "net": seg.get("net"),
                    "delay": seg.get("delay"),
                })
            return {"from": cp.get("from"), "to": cp.get("to"), "path": path}
    return None


async def _run_one(nextpnr, netlist, rundir, p, speed, seed, sem):
    tag = f"s{speed}_seed{seed}"
    rep = os.path.join(rundir, f"{tag}.report.json")
    log = os.path.join(rundir, f"{tag}.log")
    cmd = [nextpnr, f"--{p.device}", "--package", p.fpga_package, "--speed", str(speed),
           "--seed", str(seed), "--freq", str(p.freq), "--threads", "1", "--json", netlist,
           "--report", rep, "--detailed-timing-report", "--timing-allow-fail",
           "--lpf-allow-unconstrained"] + list(p.args)
    async with sem:
        with open(log, "w") as fp:
            proc = await asyncio.create_subprocess_exec(*cmd, stdout=fp, stderr=fp)
            st = await proc.wait()
    res = {"speed": speed, "seed": seed, "status": st, "log": log}
    if st != 0 or not os.path.isfile(rep):
        return res
    with open(rep) as fp:
        r = json.load(fp)
    fmax = r.get("fmax", {})
    clk = next((k for k in fmax if "clock" in k), next(iter(fmax), None))
    res["fmax_mhz"] = fmax.get(clk, {}).get("achieved") if clk else None
    res["clock"] = clk
    res["utilization"] = {k: v.get("used") for k, v in r.get("utilization", {}).items()
                          if v.get("used")}
    res["critical_path"] = _crit_path(r, clk or "clock")
    return res


async def Pnr(ctxt, input):
    p = input.params
    nextpnr = shutil.which("nextpnr-ecp5")
    if nextpnr is None:
        return _error("nextpnr-ecp5 not found on PATH")
    netlists = []
    for fs in input.inputs:
        if fs.type == "std.FileSet" and fs.filetype == "yosysNetlist" \
                and "format=json" in (fs.attributes or []):
            netlists += [os.path.join(fs.basedir, f) for f in fs.files]
    if len(netlists) != 1:
        return _error(f"Pnr: want one json yosysNetlist input, got {len(netlists)}")
    stats = _files(input, "yosysStat")
    cells = {}
    if stats:
        with open(stats[0]) as fp:
            cells = _cells(json.load(fp))

    rundir = input.rundir
    os.makedirs(rundir, exist_ok=True)
    sem = asyncio.Semaphore(max(1, p.jobs))
    runs = await asyncio.gather(*[
        _run_one(nextpnr, netlists[0], rundir, p, sp, sd, sem)
        for sp in p.speeds for sd in p.seeds])
    out = {"design": p.design, "cpb": p.cpb, "device": p.device, "package": p.fpga_package,
           "freq_target": p.freq, "cells": cells, "runs": list(runs)}
    with open(os.path.join(rundir, "pnr.json"), "w") as fp:
        json.dump(out, fp, indent=2)

    markers = [TaskMarker(msg=f"nextpnr speed {r['speed']} seed {r['seed']} exited "
                              f"{r['status']} (see {r['log']})", severity=SeverityE.Error)
               for r in runs if r["status"] != 0]
    ok = [r for r in runs if r.get("fmax_mhz")]
    if ok:
        ctxt.info(f"{p.design}: Fmax {min(r['fmax_mhz'] for r in ok):.1f}-"
                  f"{max(r['fmax_mhz'] for r in ok):.1f} MHz over {len(ok)} runs")
    return TaskDataResult(
        status=1 if markers else 0, changed=True, markers=markers,
        output=[FileSet(src=input.name, filetype="pnrResult", basedir=rundir,
                        files=["pnr.json"], attributes=[f"design={p.design}"])])


def _short(name, n=48):
    """A yosys/nextpnr cell name cut to its first `n` characters: the leading
    part names the source signal; the rest is a chain of generated suffixes."""
    name = name or ""
    return name if len(name) <= n else name[:n] + "..."


def _path_summary(cp, n=12):
    """The critical path as text: one line per logic cell (with the routing into
    it), the source register first and the sink last, and the total."""
    if not cp:
        return []
    lines, route, total = [], 0.0, 0.0
    for seg in cp["path"]:
        d = seg.get("delay") or 0.0
        total += d
        t = seg.get("type")
        if t == "routing":
            route += d
            continue
        cell = seg.get("to") if t == "setup" else seg.get("from")
        lines.append(f"{t:9s} {d:6.3f} ns  (+route {route:6.3f})  {_short(cell)}")
        route = 0.0
    if len(lines) > 2 * n:
        lines = lines[:n] + [f"... {len(lines) - 2 * n} more ..."] + lines[-n:]
    lines.append(f"total {total:.3f} ns")
    if len(lines) > 2 * n:
        lines = lines[:n] + [f"... {len(lines) - 2 * n} more ..."] + lines[-n:]
    return lines


async def Results(ctxt, input):
    rows, paths = [], {}
    for f in _files(input, "pnrResult"):
        with open(f) as fp:
            d = json.load(fp)
        for sp in sorted({r["speed"] for r in d["runs"]}):
            ok = [r for r in d["runs"] if r["speed"] == sp and r.get("fmax_mhz")]
            if not ok:
                rows.append({"design": d["design"], "speed": sp, "fmax": None})
                continue
            fm = [r["fmax_mhz"] for r in ok]
            best = max(ok, key=lambda r: r["fmax_mhz"])
            med = statistics.median(fm)
            cpb = d.get("cpb") or 0
            row = {"design": d["design"], "speed": sp, "cpb": cpb,
                   "fmax_min": min(fm), "fmax_med": med,
                   "fmax_max": max(fm), "seeds": len(ok), **d["cells"]}
            if cpb:
                row["mblocks"] = med / cpb
                row["lut_ns"] = d["cells"].get("LUT4", 0) * cpb * 1000.0 / med
            rows.append(row)
            paths[f"{d['design']} speed {sp} seed {best['seed']}"] = best.get("critical_path")
    rows.sort(key=lambda r: (r["speed"], r["design"]))
    rundir = input.rundir
    os.makedirs(rundir, exist_ok=True)
    with open(os.path.join(rundir, "results.json"), "w") as fp:
        json.dump({"rows": rows, "critical_paths": paths}, fp, indent=2)

    md = ["| design | speed | Fmax min | median | max (MHz) | seeds | LUT4 | FF | CCU2C "
          "| DPR16X4 | DP16KD | cycles/block | Mblocks/s | LUT4 x ns/block |",
          "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        if r.get("fmax_med") is None:
            md.append(f"| {r['design']} | {r['speed']} | failed |" + " |" * 11)
            continue
        rate = f"{r['mblocks']:.2f} | {r['lut_ns']:.0f}" if r.get("cpb") else " | "
        md.append(f"| {r['design']} | {r['speed']} | {r['fmax_min']:.1f} | {r['fmax_med']:.1f} | "
                  f"{r['fmax_max']:.1f} | {r['seeds']} | {r.get('LUT4', '')} | {r.get('FF', '')} | "
                  f"{r.get('CCU2C', '')} | {r.get('DPR16X4', '')} | {r.get('DP16KD', '')} | "
                  f"{r.get('cpb') or ''} | {rate} |")
    for k, cp in paths.items():
        md += ["", f"### Critical path: {k}", ""]
        if cp:
            md += [f"from `{cp['from']}` to `{cp['to']}`", "", "```"] + _path_summary(cp) + ["```"]
    with open(os.path.join(rundir, "results.md"), "w") as fp:
        fp.write("\n".join(md) + "\n")
    ctxt.info("results: " + os.path.join(rundir, "results.md"))
    return TaskDataResult(status=0, changed=True, output=[
        FileSet(src=input.name, filetype="pnrSummary", basedir=rundir,
                files=["results.json", "results.md"])])
