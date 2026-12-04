"""Sv2v: one Verilog-2005 file from a row's SystemVerilog sources, for
orfs.Synth (sky130 flow, syn/sky130/flow.yaml). yosys's own reader rejects
package imports in module headers, so every row goes through sv2v the same
way. (yosys's built-in read_slang also accepts them: set SYNTH_HDL_FRONTEND=slang
and feed the SV directly; sv2v is kept so all rows share one front-end.) Input: verilogSource and
systemVerilogSource FileSets, in order. Output: verilogSource `<top>.v`.
"""
import os

from dv_flow.mgr import FileSet, SeverityE, TaskDataResult, TaskMarker


async def Sv2v(ctxt, input):
    files = []
    for fs in input.inputs:
        if fs.type == "std.FileSet" and fs.filetype in ("verilogSource",
                                                         "systemVerilogSource"):
            files += [os.path.join(fs.basedir, f) for f in fs.files]
    out = "%s.v" % input.params.top
    cmd = ["sv2v", "--top=%s" % input.params.top,
           "-w", os.path.join(input.rundir, out)] + files
    status = await ctxt.exec(cmd, logfile="sv2v.log")
    if status:
        return TaskDataResult(status=status, changed=False, output=[], markers=[
            TaskMarker(msg="sv2v failed: see sv2v.log", severity=SeverityE.Error)])
    return TaskDataResult(status=0, changed=True, output=[
        FileSet(src=input.name, filetype="verilogSource",
                basedir=input.rundir, files=[out])])
