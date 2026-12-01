# Synthesis algorithms: implementation, test and doc plan

Plan, 2026-11-29. This plan breaks the roadmap in fw-hdl's
`docs/design/synthesis-algorithms-roadmap.md` (written "the roadmap"
below) into steps that the work-packet engine can do one at a time. Each
step says what to build, what to test, how fw-des validates it, and what
to document.

The roadmap gives the why: the XLS survey, the gap analysis and the
projected benefits. This file gives the how and the order, and keeps the
status. A fresh session should be able to pick up from §0 alone.

## Hand-off rules (read first)

- **Start condition.** Start only after the Q3 agent has finished, with
  `syn/results-q3.md` final and `ppa-plan.md` §0 showing Q3 done. Q3 edits
  `from_core.py`, `run_lower.py` and fw-des's flows, and this plan edits
  them too.
- **One step a session.** Pick the first step in §0 that is `todo` and
  whose dependencies are `done`. Do it, run its gates (§2), update §0 and
  the step's docs, then stop with a checkpoint.
- **Stop for the owner** at every step marked **[owner]**. These are:
  - design reviews;
  - requests to dv-solve, a repository this packet doesn't own;
  - flipping a default;
  - removing Q3's point fixes;
  - anything that needs an XLS install in CI.

  Write down the question, set the step to `blocked: owner`, and go on to
  the next step that doesn't depend on it.
- **No commits or pushes.** The owner handles git. Leave changes in the
  working trees of `packages/*` and of fw-des.
- **Repository rules**, from `ppa-plan.md` §5 and each package's AGENTS.md:
  - Zuspec IR is the front end's output. A second IR is allowed only
    behind a converter.
  - Nothing XLS-specific goes outside `zuspec-be-xls`.
  - dv-solve never sees Zuspec IR. Only the adapter does.
  - Use Verilator only.
  - Never commit vendor tool output.
- **Logs.** Build, test, sim and synthesis output goes to a log file under
  `rundir/` or the package's own build folder. Report pass/fail and a
  tail. Results that matter go in `syn/results-algo.md` (§2.4).
- **When a gate fails**, the step isn't done. If a QoR regression is
  inside ABC9's noise (§2.2), record it and go on. Otherwise fix it, or
  put the pass behind a flag that is off by default and record why.

## §0 Status

Status values: `todo`, `doing`, `done`, `blocked: <why>`, `skipped: <why>`.

| Step | What | Deps | Size | Status |
|---|---|---|---|---|
| **P0** | DES baseline, gates and Q3 fix flags | Q3 (done 2026-11-29) | S | done (fix flags `RunLowerOptions.q3_fix`, EmitSV `run_q3_fix_off`; benches `rtl-eq-opt`, `rtl-eq-fixoff` pass; `syn-algo`, `syn-algo-fixoff`, `syn/qor_table.py`; baseline and fix-off rows in `syn/results-algo.md`; rpc0 optimizer: did not finish in 9 min) |
| **V1a** | dv-solve adapter: `Term` to bit-vector problems, incremental session | P0 | S–M | done (zuspec-synth `zuspec.synth.solve`: `bv`, `session`, `netlist`; `tests/test_solve_bv.py`; `docs/solving.rst`; fresh problem per check and fork+kill budget, as dv-solve 0.5.0 has no assumptions or budget; every DES next-state cone `sat`, rpc1 0.04 s, rpc0 5.4 s, `syn/solve_cones.py`, `syn/results-algo.md`) |
| **V1b** | seqcorr/obsmerge on dv-solve; pysat optional | V1a | S | done (zuspec-synth `solve.cnf.cnf_solver`, `LowerOptions.sat_solver` / `$ZS_SAT_SOLVER`, default dv-solve; python-sat extra `[pysat]`; tests run on both backends, same netlists; DES rpc1/4/8 same SV hash, optimizer rpc1 0.8/0.9 s, rpc8 23.8/9.4 s pysat/dv-solve, `syn/sat_backend.py`; `rtl-eq-opt` passes; `docs/solving.rst`, `AGENTS.md`) |
| **V1c** | **[owner]** dv-solve requests (sweep, implied facts, induction, LP) | V1a | S (ours) | done (sent 2026-11-29 to project dv-solve-synth-features as a dependent task; until it lands, `zs/solve` keeps its workarounds) (fw-hdl `docs/design/dv-solve-requests.md`: sweep/AIG binding, implied facts, induction, min-cost; plus 0.5.0 gaps: no assumptions on `check`, no budget, wide-var bounds bug with repro; roadmap §1.1 links it) |
| **A0a** | Per-pass combinational equivalence (miter through V1) | V1a | M | done (zuspec-synth `proc/equiv.py`: `check_equiv` Term/netlist miters, substitutions by one induction step; `verify_passes()` / `ZSP_VERIFY_PASSES=1` / option `verify_passes` check each optimizer pass, seqcorr/obsmerge by `check_bounded`, 8 cycles from reset, one solve per cycle; DES (syn/results-algo.md "## A0a"): rpc1, rpc4 all passes equal, seeded wrong coi caught by E and lockstep; docs `docs/optimizer.rst` "Verifying a pass"; AGENTS.md rule) |
| **Z1a** | **[owner]** Optimization IR design note | P0 | S | done (fw-hdl `docs/design/opt-ir.md`, reviewed 2026-11-29: all four recommendations taken) |
| **Z1b** | Facts carried down from `from_core` as annotations | Z1a | S–M | done: tables + facts (`Netlist.fsms/ports/facts`); checker `proc/facts.py` proves codes/width on rpc1/rpc4, index range bounded (not inductive alone); SV unchanged |
| **Z1c** | Optimization and checking as pipeline stages | Z1b, A0a | S–M | done (zuspec-synth `run_lower.STAGES`/`run_stages` with `RunLowerOptions.check` after each stage; `proc/budget.py` optimizer time budget (`LowerOptions.opt_budget_s`, EmitSV `run_optimize_budget_s`; dv-solve SAT calls under a budget run in a killable child); SV unchanged; rpc0-opt finishes with 60 s: 68 -> 67 register bits, syn/results-algo.md "## Z1c") |
| **A0b** | Random `proc.ir` and `Term` generator; schedule checks | A0a | M | done (Term and process generators with DES features: 16-trip loop, S-box reads, 56-bit rotate; every-way lowering check; sweeps of 200 seeds, des off and on, clean past regressions 37, 67, 82, des 41; coverage in results-algo.md "A0b") |
| **A0c** | Pass bisection and per-pass metrics | Z1c | S | done (zuspec-synth `LowerOptions.pass_limit` / `$ZSP_PASS_LIMIT`, `pass_log` / `$ZSP_PASS_LOG` JSON lines, EmitSV writes `opt-passes.jsonl`; `equiv.first_bad_pass` + `syn/qor_table.py --bisect`, seeded bad coi named; DES rpc1-opt/rpc4-opt: only seqcorr and coi change anything, seqcorr ~95% of time, syn/results-algo.md "## A0c"; docs `docs/optimizer.rst` "Debugging a pass") |
| **A1** | Pass manager and shared analyses (known bits, intervals) | Z1c, A0a | M | done (zuspec-synth `opt/manager.py` PassManager with pipelines as data (Pass/Fixpoint/When/Repeat/Note), today's `optimize()` through it, same results; `opt/analysis.py` known bits, intervals, union, bit count, seeded from facts, invalidated per pass; soundness fuzz on terms and lowered processes + incremental-vs-fresh, `tests/test_opt_analyses.py`; DES rpc1 0.002 s, rpc0 0.02 s for all terms, `syn/analysis_time.py`; round index `run_i` is [0,16] (exit value held), [0,15] needs context narrowing (A3); docs `docs/optimizer.rst` "Pass manager", "Analyses") |
| **A6a** | Profile the optimizer on rpc0 | P0 | S | done (`syn/profile_opt.py`; rpc0 with 480 s budget: 469 s in one SAT call, seqcorr's base-case query with every candidate pair ORed into one miter over the whole netlist; Python structures < 10 s; rpc4: optimize 5.2 s, seqcorr 4.3 s (SAT 1.2, simulate 0.9, own 1.2); all other passes < 1 s; A6b builds per-pair SAT first; roadmap §6 Python risk unchanged; syn/results-algo.md "## A6a") |
| **A6b** | Sweeping and register correspondence through dv-solve | A6a, V1b, (V1c) | M | done (A6b.1: seqcorr proves pairs in batches on cones, merges proved pairs in the base case; rpc4 same merges; rpc0 finishes in 115 s with pysat batch 1, not yet with dv-solve; syn/results-algo.md "## A6b.1". A6b.2: pysat gets a conflict limit per query and an adaptive batch; rpc0 emit with the optimizer 55-77 s on pysat, same size (10264 -> 9876), rpc0-opt bench passes; dv-solve 411 s. **Decision for A6c:** seqcorr needs pysat (python-sat, extra `[pysat]`) to meet 120 s on rpc0 until dv-solve gets incremental solving (request dv-solve-synth); syn/results-algo.md "## A6b.2"; syn-algo on pysat: rpc0-opt 9542 LUT4 vs rpc0 10428, rpc4-opt 2525 vs 2343 (loses carry chains). A6b.3: knobs documented in zuspec-synth docs/optimizer.rst "Sweeping") |
| **A6c** | **[owner]** `optimize` on by default for `run()` lowering | A6b | S | done (owner yes 2026-11-30: `RunLowerOptions.optimize` and EmitSV `run_optimize` default on, `optimize_budget_s` 180; `solve.cnf.DEFAULT_BACKEND` pysat when installed, else dv-solve. Fix-off views keep it off. L: rtl-eq 18, rtl-eq-opt 3, rtl-eq-fixoff 6, smoke, q1, eq pass; U: fe-sv full suite passes (test_api_iterative_lowering now emits with the optimizer off), zuspec-synth 79 failed / 97 errors as before) |
| **X1** | One engine interface; XLS as a peer engine and QoR oracle | P0 | M | X1.1 done (engine catalogue); X1.2 done (EmitSV run_engine, local engines); X1.3a done (5 IR-shape gaps); X1.3b/c done (be-xls `from_fesv` normalizes fe-sv's run(); rpc1 DES accepted, built, correct in the be-xls interpreter); X1.3d done (q1-round's wires become XLS level ports); X1.3e.1-2 done (XLS q1-round cycle-equal to the SV; EmitSV `block_engines` splices it, `dfm run q1-xls` passes); X1.3e.3 done (rpc1 run() built by XLS and spliced; `rtl-eq-ao-rpc1-xls` passes, a whole DES per cycle); X1.3e.4 done (oracle rows in results-algo.md: XLS whole DES 9340 LUT4 vs rpc0 10428, round 731 vs 554; XLS's run() is unflopped); X1.4 done (zuspec-synth docs/engines.rst; process-synthesis S9 and roadmap status). **done** |
| **Z1d** | Netlist passes move to the optimization IR | A1 | M–L | done (Z1d.1 golden record, Z1d.2 passes in opt package, Z1d.3 one entry point `opt.pipeline.optimize`, no `_OPT`, Z1d.4 tables kept valid after every pass: `prune_tables`, `check_tables`; Z1d.5 docs and results, "Two IR levels" risk closed; Z1d.6 `proc.lower`'s re-exported pass names removed; `lower.optimize` wrapper kept) |
| **A3** | Narrowing from known bits, ranges and context | A1 | S–M | done (A3.1 `opt/narrow.py` `narrow_ops`: add/sub/mul/ite on known-zero high bits, add/sub/mul and eq/ult/slt on sign or zero extensions; in the BASIC fixpoint before coi; `tests/test_opt_narrow.py`; golden re-baselined. A3.2 `narrow_regs`: registers whose high bits stay zero, by induction over all registers with select-arm bounds (`reg_bits`); no DES register changes, 6 fuzz cases do. A3.3 select arms: `narrow_term` narrows each `ite` arm under the select's bound (`x<K`, `K<x`, `x==K` -> constant), per-arm BitCount for a var, top-down before the select is rebuilt; no DES SV change, 7 fuzz cases change; rpc1's `run_i` is already 4 bits, its left-over 5-bit `run_i+1 == 15` is a word rewrite (A2/A3.5). A3.4 `narrow_tables`: a select or compare that reads one var of <= 6 known bits through wider arithmetic becomes a constant table on the var (1-bit with one hit: `x == K`); golden 1b met: `rtl-emit-rpc1-no1b-opt` (fix 1b off, optimizer on) emits the same SV as rpc1, no subtractor ahead of `SHIFT_T`, and `run_i+1 == 15` became `run_i == 14`; rpc1/2/4/8 SV changed, rtl-eq + new `rtl-eq-spl-rpc1-no1b-opt` pass. A3.5 add chains in `_narrow`: `(x+k1)+k2` -> `x+(k1+k2)` (also through a non-wrapping zero extension), add/sub with known-zero low bits add only the high bits; rpc4's step counter `{0,1+(1+(1+{i[3:2],00}))}+1` became a 2-bit increment, rpc2's a 4-bit one; rpc2/4/8 SV changed, rtl-eq + rtl-eq-opt pass. A3.6 Q: rpc1 with fix 1b off and narrowing on = rpc1 = 893/131/110.5/139.9 vs q3-rpc1 845/136/111.3/144.6, noise by §2.2 (rpc4 moves the other way); against narrowing off (`ZSP_NARROW=0`) rpc1 +17% / rpc2 +12% / rpc4 -3% / rpc8 -18% LUT4, FF same; `syn/results-algo.md` "A3"; optimizer.rst pass list; roadmap A3 row. Not checked: golden 3b narrowing part) |
| **A5a** | Next-value merging (load-or-step, hold where unread) | A1 | M | done (A5a.1 merge_arms, A5a.2 read_states, A5a.3 hold_unread, A5a.4 cd load-or-step with fix 3c off. Q in `syn/results-algo.md` "A5a"/"A5a.6": golden 3c met, rpc1-no3c-opt 752 LUT4 vs rpc1 hand fix 811. A5a.6 kept a hybrid: OR-of-paths conditions unguarded before seqcorr, tree-shared conditions with a no-growth guard after. LUT4 vs A5a off: rpc1 -9.2%, rpc2 +2.9%, rpc4 +9.3%, rpc8 -0.5%; rpc4 needs a LUT-aware cost (follow-up). Docs optimizer.rst merge_arms; roadmap A5 row) |
| **A5b** | Invariants from port protocols, proved by induction | A5a, V1c | M | done (A5b.1 no2-opt view, A5b.2 Houdini proof, A5b.3 `protocol_fold`, A5b.4 Q in `syn/results-algo.md` "A5b": fix 2 off, optimizer on: 121-FF get queue gone, rpc1-no2-opt 1047 LUT4 / 195 FF vs 1388 / 315 without the pass; +64 FF put register and +236 LUT4 vs the hand fix left for A5c. Docs optimizer.rst protocol_fold; roadmap A5 row) |
| **A5c** | State narrowing, provenance, dead-state elimination | A5a | S–M | done (A5c.1 put data checked only while valid; A5c.2 pass `provenance`: fix 2 off, the 64-FF put register is gone, rpc1-no2-opt 952 LUT4 / 131 FF (golden 2 met; +141 LUT4 vs hand fix); A5c.3 golden 3b met by a shorter path, rpc1-no3b-opt Fmax 127.8 vs 117.3 MHz but 1176 vs 811 LUT4 (merge_arms duplicates the cd shift, 122 LUT4; rest from the base optimizer: to A2); A5c.4 no dead or zero-width register survives, constant bits are removed by synthesis; no new pass. Results `syn/results-algo.md` "A5c"; docs optimizer.rst provenance) |
| **A2** | Word-level simplification group | A1 | M | done (A2.1: rpc1-no3b-opt growth is yosys wide-LUT mapping, not a duplicating rewrite; A2.2: `syn/qor_table.py` LUT4a column, area-only `-nowidelut` LUT4, passes judged on it; A2.3: merge_arms keeps shared selects whole, LUT4a rpc1 795->675, fix-off-opt 3b 797->662 / 2 1145->1027 / 3c 837->687; A2.4: `opt/simplify.py` pass `simplify`, 5 rules, all on: LUT4a rpc1 675->665, rpc4 -12, rpc8 +68, 3c-opt +53, A2.5: each rule measured alone, only `ite_chain` kept by default (corpus LUT4a -15; ite_lift/ult_const no change, eq_fold noise, sel_bits +154); `syn/results-algo.md` "A2") |
| **A4** | Specialization on FSM state; bounded BDD | A2 | M | done (A4.1 `opt/specialize.py` pass `specialize`: Shannon expansion on registers <= 3 bits, kept only if the DAG shrinks; A4.2 `opt/bdd.py` pass `bdd`: bounded ROBDD on 1-bit logic, DAG guard; A4.3 LUT4a on 7 DES designs: specialize no change (FSM state has 2-3 reads left after Q3/A5a), bdd rpc4 -29 / rpc8 +79; both off by default (`ZSP_SPECIALIZE=1`, `ZSP_BDD=1`); rtl-eq, rtl-eq-opt pass with both on; picorv32 cross-check not run. Docs optimizer.rst; `syn/results-algo.md` "A4") |
| **G1** | **[owner]** Q3 point fixes retired, or kept as goldens | A3, A5a–c, B4a | S | done: owner retired 1a 1b 3a 3c (off by default, flags kept: EmitSV `run_q3_fix_on` turns them on), kept 2 and 3b (3c back on by default since D1.5.2, for rpc1 Fmax); `retime_iv` on by default. rpc1 852 → 675 LUT4 (-21%), FF 131, Fmax 111.4/144.8 → 109.5/133.0 MHz (s6/s8). smoke, q1, eq, rtl-eq(-opt, -fixoff) pass. Q in `syn/results-algo.md` "G1" |
| **B1** | ECP5 delay and area model | P0 | M | done: characterization in zuspec-synth (`proc/charact`), built-in models ecp5-s6/-s8 and `aig`; back-test within ±15% at speed 6 and 8 on rpc1/2/4/8 views (`syn/b1_backtest.py`, cone cut `MERGE_MAX` 16; syn/results-algo.md "B1"); docs `docs/delay_model.rst`; roadmap row updated |
| **B2** | Timing report on the netlist, in source terms | B1 | S | done: `proc/timing.py` per-state critical paths with slack, source names per step (`via`), a state's arrival capped by the full design's; EmitSV params `timing_model`/`timing_period_ns` write `<top>.timing.txt/.json`; worst endpoint (run_lr) is nextpnr's on rpc1/2/4/8, delay within 11%, start register differs (`syn/b2_endpoints.py`, syn/results-algo.md "B2"); source lines empty on SV-front-end designs (fw-hdl-fe-sv gives no IR locs); docs `docs/delay_model.rst` "Reading the timing report" |
| **B4a** | Retiming of induction variables | A1, B2 | S–M | done: zuspec-synth stage `retime_iv` (`proc/retime_iv.py`, EmitSV `run_retime_iv`, on by default since G1): step ahead of the wait (1a) and constant starts of an index and its shadows ahead of the waiting loop before (3a). Fix 3a off + pass: SV byte-identical to the fixes on rpc1/2/4/8; rpc1-no3a-iv 852 LUT4 / 131 FF / 111.4 / 144.8 MHz = rpc1 (golden 3a met). Fix 1a is a no-op on DES (round loop lowered by `_segmented`), golden 1a met trivially. 3b (B4a.5) dropped: golden met with 3b on. Q in `syn/results-algo.md` "B4a" |
| **B3** | SDC scheduler on the proc path | A1, B1, X1, V1a | L | done: local engine `sdc` (`proc/sched/sdc.py`; `sdc:period=<p>[,model,wire,margin,keep,untimed]`): proc regions as difference constraints (causality, period from B1, I/O, outside-seen writes, backedges), Bellman-Ford feasibility, register-bit objective by min-cost flow (networkx; scipy/HiGHS not needed), period search (`min_budget`); kept loops rolled with a picked unroll k (`keep=1`); passes the random schedule checks. DES rpc0 with no ticks at 9/13.5/22 ns: 1427/700/1491 LUT4, 17/34/10 cycles per block, all meet period (hand rpc1 675/17, rpc2 1347/9; syn/results-algo.md "B3.5"). Legacy `passes/sdc_schedule.py` (PipelineIR) not reused. Docs: zuspec-synth `docs/scheduling.rst` |
| **C1** | Loop pipelining with II (Q4) | B3, A5b, run-lowering P7 | L | done: rpc0-pl9 (II 1, 15 stages cut at 9 ns) 1 block/cycle, 4889 LUT4 + 2010 FF, 116.0 / 146.8 MHz; vs ref-po-ff area 0.73x, Fmax 0.81x; vs ref-po 1.20x / 0.90x ([syn/results-algo.md](syn/results-algo.md) "C1"); gap: stage-0 handshake (C2), register carry (C3) |
| **C2** | Stall and controller generation | C1, B1 | M | done: loop attrs fw_in/fw_out (skid), fw_stall global, valid or skid:k, fw_policy=auto (= skid/skid/global); rpc0-pl9-skid 4817 LUT4 + 2197 FF, 142.0 / 172.2 MHz (goal >= 129 met; 1.10x ref-po Fmax) ([syn/results-algo.md](syn/results-algo.md) "C2"). Deviation: controllers are proc IR built by the pipeliner, not D2's controller library (not started), so the optimizer, A0a checks and timing report see them |
| **C3** | Register minimization and cross-stage rewrites | C1, A2 | S–M | done: C3.1 registers declared with live bits only (SV flops 3698 -> 2197; netlist unchanged); C3.2 none (seqcorr finds no equal stage regs); C3.3 key rotations folded (proc/permfold.py): rpc0-pl9-skid 3848 LUT4 + 2206 FF, 144.7 / 200.3 MHz (-994 LUT4; 1.06x ref-po area, 1.13x Fmax) ([syn/results-algo.md](syn/results-algo.md) "C3"). Docs in pipelining.rst, not optimizer.rst (both rewrites are outside the optimizer) |
| **B4b** | Leiserson-Saxe retiming of pipelined netlists | C1, B2 | M | done: run_lower stage `retime` (opt-in, EmitSV `run_retime`); rpc0-pl retimed 56.5 MHz s6 vs 43.1 for the 22 ns balanced cut (+31%), 2107 vs 555 FF |
| **D1** | Shape from a goal (Q5, Q6) | B1–B3, C1, C2 | M | done: estimator `proc/shape.py`, search/curve/pick `proc/shape_search.py`, goal in flow.yaml (EmitSV `run_goal_period_ns`/`run_goal_rate`, report `<top>.shapes.txt`; explicit loop attrs override); Q5 (`syn/results-q5.md`): FF exact, LUT4/period rank right within a family, pnr/est period 0.98-1.37, LUT4 0.65-1.54; Q6 (`syn/results-q6.md`): ref-ao goal picks rpc1 722 LUT4 / 119.5 MHz (vs 1033 / 115.1; with Q3 fix 3c back on by default), ref-po goal picks rpc0-pl9-skid 3848 LUT4 / 144.7 MHz (vs 3918 / 129); curve exposed as the `<top>.shapes.txt` flow report; docs zuspec-synth `docs/shapes.rst` |
| **D2** | Resource sharing and binding | A4, B1 | M | done (survey only; owner closed the pass): a netlist `share` pass would save 0 LUT4 on DES rpc1/2/4/8 (raw and -opt) and 10 of 5061 (0.2%) on fw-picorv32; exclusivity is lost after lowering, so sharing stays at the proc level (`proc/shiftshare.py` share_shifts, fw-hdl share_calls: 21% on picorv32, not on the run() path). ECP5: add/sub/compare never pay ([syn/results-algo.md](syn/results-algo.md) "D2.1"; zuspec-synth docs/optimizer.rst "Sharing") |
| **D3** | Optimization across processes | S1, A5b | L | dropped here: needs process-synthesis S1 (not started); not testable on DES |
| **E4** | Unbounded sequential equivalence | V1c | M | done: seqequiv.prove + prove_sby; rpc1, rpc4 proved unbounded (both methods); rpc0 out of reach (syn/results-algo.md "E4") |
| E1–E3 | Gate level and research | — | — | not planned (roadmap Phase 5) |

The order of the rows is the intended order of work. P0 and V1a come
first because every later step is judged by the gates P0 builds, and
proved by A0a, which needs V1a. The roadmap lists V1 and Z1 before A0. This
plan keeps that intent: the design of Z1 (Z1a) comes early, but its
restructuring steps (Z1c, Z1d) wait for A0a, so the restructuring is
checked as it lands.

## §1 fw-des as the validation corpus

fw-des has one `run()` source that lowers to several shapes, a lockstep
bench for each shape against the class model and both references, and a
synthesis and place-and-route flow with known reference numbers. That
makes it the integration test for every step here. Package unit tests show
that a pass is correct in small cases. fw-des shows that the pass is correct,
fast enough and worth having on a real design.

### §1.1 The corpus

| Item | Source | Netlist size | What it exercises | Flows |
|---|---|---|---|---|
| q1-round, q1-perm, q1-f | `tests/q1` (a `comb()` component) | about 200–900 LUT4 | combinational passes: permutations to wires, S-box tables, XOR trees | `dfm run q1`, `syn-q1` |
| q1-iter | `tests/q1` | 864 LUT4 / 125 FF | a hand-shaped iterative round: the floor for rpc1 | `syn-q1` |
| rpc1 | `fw_des`, `rounds_per_cycle = 1` | 845 LUT4 / 136 FF (Q3) | the iterative shape: proc state, the index, ports, mux merging | `rtl-eq-*-rpc1*`, `syn-q3` |
| rpc1-opt | rpc1 with `run_optimize` | 761 LUT4 / 131 FF (Q3) | the sequential optimizer on a small netlist | `rtl-eq-spl-rpc1-opt`, `syn-q3-rpc1-opt` |
| rpc2, rpc4, rpc8 | `rounds_per_cycle = 2, 4, 8` | between rpc1 and rpc0 | scaling with unrolling; the area-rate curve | `rtl-eq-ao-rpc{2,4,8}` (the plan adds `syn-algo-rpc{2,4,8}`) |
| rpc0 | `rounds_per_cycle = 0` | 11925 LUT4 (Q2) | scaling: the optimizer didn't finish in 25 min | `rtl-eq-*-rpc0*`, `syn-q2-rpc0` |
| pipelined | Q4 annotations (C1 onward) | 4889 LUT4 / 2010 FF (C1, rpc0-pl9) | pipelining, stalls, register minimization | `rtl-eq-pl`, `syn-algo-rpc0-pl9-pnr` |
| ref-ao, ref-po, ref-po-ff | freecores wrappers | 1033 / 3702 LUT4 | references, unchanged | `syn-ecp5` |

Confirm the Q3 numbers against `syn/results-q3.md` in P0. They are
copied here from `ppa-plan.md` §0.

### §1.2 The Q3 point fixes as goldens

Q3 fixed three Q2 causes by hand in `from_core.py` and `run_lower.py`
(`syn/results-q3.md`, fixes 1a, 1b, 2, 3a, 3b, 3c). The roadmap turns each one
into a general pass. fw-des checks that the pass recovers the fix:

| Q3 fix | General step | Golden check |
|---|---|---|
| 1a: the index's step ahead of the tick | B4a | fix 1a off, B4a on: rpc1 within noise of q3-rpc1, and the same index path in the timing report (B2) |
| 1b: a table at `16 - i` folded into a table on `i` | A3 (+ A2's table rules) | fix 1b off, A3 on: no subtractor ahead of the `SHIFT_T` read |
| 2: no get queue on pin ports; the put item read from `lr` | A5b (queue), A5c (provenance) | fix 2 off, A5b and A5c on: FF = 136, no 121-FF queue, no 64-FF put register |
| 3a: the index's start ahead of the get's wait | B4a | as 1a |
| 3b: a register for each narrow value of the index | A3 + B4a | fix 3b off: four 1-bit flops, or a path no longer than with the fix |
| 3c: hold where unread (load-or-step) | A5a | fix 3c off, A5a on: `cd` is load-or-step, LUT4 within noise |

P0 adds a flag for each fix so that it can be turned off one at a time.
G1 decides with the owner whether each fix is retired, or stays as a fast
path that the general pass must equal.

G1 outcome (owner, 2026-11-30): 1a, 1b, 3a and 3c are retired: off by
default, their passes (`retime_iv`, `narrow_tables`, `hold_unread` +
`merge_arms`) do the work; EmitSV `run_q3_fix_on` turns them back on. 2 and
3b stay on by default as hand fixes.

## §2 Gates

Each step lists the gates it must pass. The names are used in §3.

### §2.1 Correctness gates

- **L (lockstep).** `dfm run rtl-eq`: 18 benches, lockstep, 0 differing.
  Also `dfm run smoke`, `dfm run q1` and `dfm run eq`. When a step changes
  what the optimizer does, the `-opt` benches run too. P0 adds them for
  rpc0, rpc1 and rpc4 (today there is only `rtl-eq-spl-rpc1-opt`).
- **U (units).** The changed packages' own tests, each in full:
  - `zuspec-synth`: `pytest tests`, 101 files, including `test_proc_*`;
  - `fw-hdl-fe-sv`: `pytest tests`, including `tests/e2e/test_run_lower.py`;
  - `zuspec-be-sv` and `zuspec-be-xls`, if touched.

  A step is done only if each suite still passes, with the same skips as
  before the step. zuspec-synth's suite isn't clean today. At the end of Q3
  it had 79 failed and 97 errors, and it needs
  `--continue-on-collection-errors` because of an existing `zuspec.cli`
  import error in `test_synth_command.py`. So for zuspec-synth the gate is
  no new failures or errors against the counts P0 records.
  zuspec-be-sv's 13 known `test_mmr_to_sv` failures are counted the same
  way.
- **E (equivalence, after A0a).** Under the A0 debug flag, every pass on
  every netlist in the corpus checks its output against its input:
  q1-round, rpc1, rpc4, and rpc0 when A6b allows. A pass that gets
  `unknown` keeps its input logic and records it. A step must add 0 `fail`
  and 0 new `unknown` results.

### §2.2 QoR gate

- **Q.** `dfm run -j 4 syn-algo` (added in P0) runs synthesis and
  place-and-route on the corpus. It uses LFE5U-85F at speeds 6 and 8, three
  seeds each, and reports the median.
- **Noise.** `syn/results-q3.md` measured ABC9's LUT4 count moving ±10%
  with small RTL changes.
  - A change counts as a gain or a regression only if it moves LUT4 or
    Fmax by more than 5% on rpc1, and in the same direction on q1-iter or
    rpc4.
  - A smaller move is recorded as noise.
  - FF counts are exact and have no noise band.
- **Pass.** No regression against the latest row in `syn/results-algo.md`.
  A step that claims a benefit must show it, or explain why it didn't come.

### §2.3 Runtime gate

- **T.** The time to lower each corpus item (`Elaborate` through
  `EmitSV`), with the optimizer off and on. `syn-algo` records it to the
  `rundir` logs, and the step's row in `syn/results-algo.md` lists it.
- A step may not make rpc1's lowering more than 20% slower unless it says
  why.
- rpc0 with the optimizer has a hard budget, which A6 sets (target: under
  2 min).

### §2.4 Results record

`syn/results-algo.md` holds one table that grows by a row per step:
- step;
- for rpc1, rpc1-opt, rpc4 and rpc0: LUT4, FF, and Fmax at speeds 6 and 8;
- lowering time;
- L, U and E outcomes;
- a one-line note.

Analysis that runs longer than a few lines goes in a section per step under
the table. The first row is P0's baseline.

## §3 Steps

Paths: `zs/` is `packages/zuspec-synth/src/zuspec/synth/`, and `zs-t/` is
`packages/zuspec-synth/tests/`. The roadmap's IDs and section numbers are
kept, so each step can be traced back to its projected benefit there.

### P0: DES baseline, gates and Q3 fix flags

- **Build:**
  - `syn-algo`, a dfm task in `syn/flow.yaml` covering the corpus:
    - rpc1, rpc1-opt, rpc4 and rpc0, using the Q2 and Q3 view tasks;
    - new views for rpc2, rpc4 and rpc8;
    - q1-iter.
  - `syn/qor_table.py`, which reads the `Results` outputs and the lowering
    time logs and prints a §2.4 row.
  - `-opt` lockstep benches for rpc0, rpc1 and rpc4 in `tests/eq/flow.yaml`,
    with an `rtl-eq-opt` umbrella. Don't add rpc0-opt to `rtl-eq-opt` until
    A6b makes rpc0's optimization finish; until then, leave it named but
    not run by default.
  - In `RunLowerOptions` (`zs/passes/run_lower.py`) and `from_core.py`, a
    flag for each Q3 fix (`q3_fix = {"1a", "1b", "2", "3a", "3b", "3c"}`,
    all on by default) and a way to pass it through `EmitSV`. All on gives
    exactly the netlist from before. Fix 3c already has one: `hold_free`
    in `proc/lower.py`, together with `Await.observe` in `proc/ir.py`.
    Reuse it rather than adding a second flag.
- **Test:**
  - L with all fixes on: no change.
  - For each fix off in turn, L still passes. The fixes are optimizations,
    so the result stays correct, only worse.
  - Unit tests for the flags in `zs-t/test_proc_from_core.py`.
- **Validate on DES:**
  - Run `syn-algo` once with all fixes on. That is the baseline row.
  - Run it again for each fix off, which gives six rows for §1.2. These
    tell each general pass what it has to recover.
  - Record the rpc0 optimizer's time, or "did not finish in N min", as T's
    baseline.
- **Docs:**
  - `syn/results-algo.md`: the table and the baseline rows.
  - README: `syn-algo` and `rtl-eq-opt`.
  - The roadmap: a pointer line to this plan.

### V1a: dv-solve adapter

- **Build:** `zs/solve/`, an adapter subpackage inside zuspec-synth. It
  follows zuspec-solver's pattern, and moves to a package of its own only
  if a second consumer needs it.
  - `bv.py`: maps a `Term` DAG, from `zs/proc/term.py`, to a dv-solve
    bit-vector problem through `dv_solve.builder`. Every `Term` op is
    mapped, with exact widths. An op that isn't supported raises a named
    error, never a wrong encoding.
  - `session.py`: one incremental `BVSatCtx(problem, incremental=True)`
    per check or test. It offers `check(assumptions)` returning
    `sat`/`unsat`/`unknown`, a model, and a budget in conflicts or seconds.
  - `netlist.py`: maps a netlist's combinational cones to bit-vector
    problems. Registers are cut into free inputs.
  - The dv-solve 0.5.0 Python API has no AIG entry point; only
    `dvs_bbsolver_num_aig_ands` is bound. So V1a works at the bit-vector
    level, and AIG-level work waits for V1c.
  - Add dv-solve to zuspec-synth's `pyproject.toml` `dependencies`. It is
    already in `ivpm.yaml`.
- **Test:** `zs-t/test_solve_bv.py`:
  - For each `Term` op, at several widths, random input values: the solver
    model and `term.py`'s evaluation agree.
  - Known equalities are proved `unsat` (for example `a ^ a == 0`), and
    known inequalities give a counterexample.
  - A budget that runs out gives `unknown`.
- **Validate on DES:** encode every next-state cone of rpc1's netlist and
  check that each cone is satisfiable. Time it and record it. This is the
  first measure of dv-solve's speed on DES (T).
- **Docs:**
  - zuspec-synth `docs/solving.rst`, new: the adapter's boundary, the op
    mapping table, the `unknown` contract, and budgets.
  - The roadmap §1.1: "V1a done".

### V1b: seqcorr and obsmerge on dv-solve

- **Build:**
  - A backend switch in `zs/proc/seqcorr.py` and `obsmerge.py`:
    `solver="dv-solve" | "pysat"`. The SAT calls go through `zs/solve/`.
  - `python-sat` becomes an optional extra in `pyproject.toml`.
- **Test:**
  - `zs-t/test_proc_seqcorr.py` and `test_proc_obsmerge.py`, run with both
    backends (parametrize). They must give the same merges.
- **Validate on DES:**
  - rpc1-opt with each backend: the netlists are the same (a hash of the
    emitted SV).
  - L on `rtl-eq-spl-rpc1-opt`.
  - T: the optimizer's time on rpc1 with each backend.
  - Q only if the netlists differ, which they shouldn't.
- **Docs:** `docs/solving.rst` gets a section on the backend switch.
  zuspec-synth's AGENTS.md gets the rule: no new direct pysat use.

### V1c [owner]: dv-solve requests

- **Do:** write `docs/design/dv-solve-requests.md` in fw-hdl, with one
  section per request:
  1. a sweeping/fraig API over an AIG, with a time budget, progress
     reporting, and the Python binding of `dvs_aig`;
  2. an implied-facts entry point: given a problem and assumptions, return
     the known bits and bounds of chosen variables;
  3. an induction helper: base and step on one incremental instance, with
     k as a parameter;
  4. optionally, a min-cost objective over difference constraints (B3).

  Each section gives:
  - the API we would call;
  - the sizes it must handle, from DES's rpc0 netlist and from the
    profile in A6a once that exists;
  - the fallback while the request is open (roadmap §6).
- **Stop.** The owner takes these to dv-solve. Don't edit dv-solve's
  repository from this packet.
- **Docs:** the roadmap §1.1 links to the requests file.

### A0a: per-pass combinational equivalence

- **Build:**
  - `zs/proc/equiv.py`:
    - `check_equiv(before, after)` for two `Term` DAGs, and for two
      netlists with matching registers. It builds a miter: register
      outputs and inputs are free variables, and register inputs and
      outputs are compared. The miter goes through V1a.
    - A context manager, `verify_passes()`, and a debug flag, environment
      variable `ZSP_VERIFY_PASSES=1` and option `verify_passes`. With it
      on, every pass that changes a netlist is checked.
  - `proc/miter.py` (sby) stays as a second opinion for sequential checks.
- **Test:**
  - `zs-t/test_proc_equiv.py`: identical netlists pass. A wrong rewrite is
    caught with a counterexample. The seeded wrong rewrites are: swapping
    two mux arms, an off-by-one in a slice, and dropping a register's
    enable.
  - Run U with `ZSP_VERIFY_PASSES=1` in CI-like mode once and record the
    time.
- **Validate on DES:**
  - Run E on rpc1, rpc1-opt and q1-round: the optimizer's passes are each
    checked, with 0 fail.
  - rpc4: if the time is too long, the time goes in the results row.
  - Seed the wrong rewrite into the optimizer on rpc1. E must catch it, and
    L must also fail. That shows E is at least as strong as L on this case.
- **Docs:** zuspec-synth `docs/optimizer.rst`, new, a section on how to
  verify a pass. The AGENTS.md rule: every new pass is run under
  `verify_passes` in its unit tests.

### Z1a [owner]: the optimization IR design note

- **Do:** write `docs/design/opt-ir.md` in fw-hdl, next to the roadmap. It
  covers:
  - What the optimization IR is. It is `Term` based. Registers, process
    states and port endpoints (`get`/`put` with their protocol) are
    first-class nodes, and annotations carry facts.
  - Which of today's structures it replaces or wraps: the netlist in
    `proc/lower.py`, and `proc.ir` after scheduling.
  - Where the schedule sits: either as a transformation on this IR, or
    still before it, with the reasons.
  - The answer to D3's debt (process-synthesis §14). Either `proc.ir`
    becomes a documented Zuspec IR layer, or it is folded in.
  - The migration path, which keeps the old path until the new one gives
    equal or better netlists on every corpus item (roadmap §6, "Pipeline
    churn").
  - Which annotations Z1b adds.
- **Stop** for the owner's review. Z1b–Z1d follow the reviewed note.

### Z1b: facts carried down

- **Build:** in `from_core.py` and `lower.py`, annotations on netlist nodes
  and registers:
  - a loop index's range from `trip`;
  - the declared width;
  - a port's protocol and role (pin get, pin put, queue);
  - the observe window (`Await.observe`, from Q3 fix 3c);
  - a state register's reachable codes.

  The annotations survive `lower` and `optimize()`, and every rewrite
  either keeps them or drops them. A fact is never left stale.
- **Test:**
  - `zs-t/test_proc_facts.py`: each annotation is present on small
    processes.
  - A fact checker: under A0a's solver, each fact is an invariant of the
    netlist. Ranges and reachable codes are checked by induction, and
    until V1c by bounded unrolling.
- **Validate on DES:** rpc1's index register carries `[0, 15]`; the req and
  rsp ports carry pin ready/valid; the state register carries its codes. The
  fact checker passes on rpc1 and rpc4. L: no change in the emitted SV,
  since annotations alone change nothing.
- **Docs:** `opt-ir.md` gets the list of annotations, as built.

### Z1c: optimization and checking as stages

- **Build:**
  - The lowering pipeline, `run_lower.py` and `lower.py`, becomes a list of
    named stages. Today's stages are kept, plus an `optimize` stage with a
    time budget, and a check hook between stages (A0a). Today's options
    pick which stages run. Defaults are unchanged: `optimize` stays off
    until A6c.
  - Reconcile the `_OPT` defaults (`lower.py:1738`) with `LowerOptions`
    (roadmap §3).
- **Test:**
  - U.
  - A test that the stage list with today's options gives byte-identical
    SV on `zs-t` examples.
  - A test that the budget stops `optimize` and keeps a correct netlist.
- **Validate on DES:**
  - L.
  - The emitted SV for rpc1, rpc4 and rpc0 is byte-identical to before.
  - rpc0 with `optimize` and a 60 s budget finishes, passes L, and its row
    is recorded. It is the first time rpc0-opt has a result at all.
- **Docs:** `optimizer.rst` gets the stage list and the budget.

### A0b: random generator and schedule checks

- **Build:** `zs-t/gen/`:
  - A seeded generator of `Term` DAGs, with all ops and widths.
  - A seeded generator of small `proc.ir` processes: awaits, loops with
    trips, pin and queue ports, ticks.
  - A driver that lowers each process under every scheduler (`as-written`,
    `random`, `delay`) and with each optimization level. It checks the
    result against the as-written lowering, combinationally with A0a, and
    by a short random simulation with `proc/cosim.py`.
- **Test:**
  - `zs-t/test_fuzz_proc.py` runs 200 seeds by default, and 10k under a
    `slow` mark.
  - A failing seed is saved under `zs-t/data/fuzz/` as a regression case.
- **Validate on DES:**
  - The generator's parameters are tuned until its processes cover DES's
    features: the 16-trip loop, a pin get and put, table reads, and a
    56-bit rotate.
  - Record the coverage in the results file.
- **Docs:** `optimizer.rst` gets a section on fuzzing.

### A0c: pass bisection and per-pass metrics

- **Build:**
  - `ZSP_PASS_LIMIT=N`: run only the first N pass applications.
  - A per-pass log: the pass name, the time, and the node and register
    counts before and after. It goes to the run's log folder.
  - `syn/qor_table.py` can bisect: it lowers and runs L at each N until the
    first failing pass.
- **Test:** a unit test with a seeded bad pass. Bisection names it.
- **Validate on DES:** run the per-pass log on rpc1-opt. The record shows
  which passes do the work on DES, which is A6a's input.
- **Docs:** `optimizer.rst` gets a section on debugging a pass.

### A1: pass manager and shared analyses

- **Build:**
  - `zs/opt/`:
    - `PassManager`: passes, fixpoint groups, opt levels, and a pipeline
      written as data.
    - `Analysis` with invalidation on rewrite.
    - Analyses: known bits (ternary), intervals, a bit count, and a union.
      They are keyed on hash-consed `Term` ids and seeded from Z1b's facts.
  - Facts that need a solver go to V1a (or V1c's entry point when it
    exists), under a budget. Local rules stay in Python.
  - Today's `optimize()` passes run as one group in the manager, with the
    same order and results.
- **Test:**
  - `zs-t/test_opt_analyses.py`: hand cases.
  - Soundness fuzzing with A0b: for a random term and random inputs, the
    value never contradicts a fact. Run 10k seeds under `slow`.
  - Incrementality: after a rewrite, the facts recomputed equal a fresh
    run.
- **Validate on DES:**
  - On rpc1 and rpc0, the analyses run within budget (target: rpc0 under
    30 s), and the time is recorded.
  - The index's range `[0, 15]` and the 1-bit index tests are found.
  - Netlists are unchanged: L, and the SV hash matches.
- **Docs:** `optimizer.rst` gets the pass manager, how to write a pass, and
  the analysis API.

### A6a: profile the optimizer on rpc0

- **Do:**
  - Profile `optimize()` on rpc0 with `cProfile`, with a 10 min cap. Also
    profile rpc4.
  - Find where the time goes: seqcorr SAT, obsmerge, simulation, or the
    Python structures themselves.
  - Write the result in `syn/results-algo.md` under an "A6a" section.
- **Decide** from it what A6b builds first. The roadmap assumes SAT in
  seqcorr and obsmerge. If the time goes to Python structures instead, A6b
  changes and the roadmap's risk note (§6, Python performance) gets
  updated.

### A6b: sweeping and register correspondence through dv-solve

- **Build:**
  - First (from A6a): replace seqcorr's single ORed-miter query with
    per-pair checks in topological order, merging each proved pair so
    later cones shrink; an unproved pair within its budget is dropped.
  - Simulation-proposed equivalence classes, then a SAT check per class,
    limited to cones, with a budget per class and overall. Register
    correspondence works by partition.
  - It uses V1c's sweeping API when that exists. Until then it uses V1a's
    incremental bit-vector sessions on cones, which is the fallback in
    roadmap §6.
  - The old seqcorr and obsmerge stay as an option for comparison.
- **Test:**
  - `zs-t/test_proc_sweep.py`: the same merges as seqcorr on its tests.
  - E on every merge.
  - The budget is honored.
- **Validate on DES:**
  - T: rpc0-opt finishes in under 2 min. That is the roadmap's target.
  - Q: rpc0-opt, rpc4-opt and rpc1-opt are no worse than seqcorr's result
    where seqcorr finishes (rpc1-opt: 761 LUT4 or within noise).
  - L: `rtl-eq-opt`, now including rpc0-opt.
  - Add `syn-algo` rows for rpc0-opt.
- **Docs:** `optimizer.rst` gets sweeping and its budgets. The roadmap's
  A6 row gets the measured numbers.

### A6c [owner]: `optimize` on by default

- **Do:** propose flipping `RunLowerOptions.optimize` to True, with A6b's
  numbers. Stop for the owner.
- **On yes:**
  - Flip the default.
  - Run L and U.
  - Update `ppa-plan.md` §0.
  - Update `syn/results-q3.md`: the default rpc1 is now q3-rpc1-opt.

### X1: one engine interface, XLS as a peer

- **Build:**
  - Join `zs/proc/sched/__init__.py`'s local schedulers and
    `zuspec-ir-core`'s `engine.py` into one engine interface, following
    process-synthesis S9.
  - The fe-sv driver gets an `engine` option for `run()`.
  - `zuspec-be-xls` registers `xls` as one choice, entirely inside the
    adapter. No XLS types appear outside `zuspec-be-xls`.
- **Test:**
  - The existing engine tests.
  - A test that `engine=as-written` is byte-identical to today.
  - The XLS engine's tests run only when an XLS install is found. Mark
    them `xls`, and skip them otherwise.
- **Validate on DES:**
  - q1-round through the XLS engine: L on `dfm run q1`, and Q against our
    q1-round row.
  - rpc1 through XLS, if the adapter supports a `run()` with ports;
    otherwise record why not.
  - These XLS rows go in `syn/results-algo.md` as an "oracle" column.
  - **[owner]:** whether the oracle runs in CI.
- **Docs:**
  - process-synthesis S9's status.
  - `docs/engines.rst`, new or extended: the interface and choosing an
    engine.
  - The roadmap: X1 done.

### Z1d: netlist passes on the optimization IR

- **Build:**
  - Move `optimize()`'s passes and A1's manager onto the IR from Z1a, one
    pass at a time.
  - Each move is gated by an identical-netlist check on the corpus, or a
    better one that E proves.
  - Proc-level passes (A5, B4a) are written against this IR from the
    start.
  - The old path stays until every corpus item matches, then it is
    removed **[owner]**.
- **Test:**
  - U.
  - A0b's fuzzer over both paths: same results.
- **Validate on DES:** L, E, Q and T on the whole corpus after each move.
  A row in the results file for each group of moves.
- **Docs:** `opt-ir.md`, as built. The roadmap's "Two IR levels" risk is
  closed.
- **Status (Z1d.5):** docs done (`optimizer.rst` entry point, passes and
  "Tables kept valid"; `opt-ir.md` §1, §5.4, §6 as built). The roadmap's
  "Two IR levels" risk is marked closed: netlist passes on the optimization
  IR in `opt/passes.py`, proc-level passes on `proc.ir`. Results:
  `syn/results-algo.md` "Z1d".
- **Status (Z1d.6, done):** owner chose "private names only": `proc.lower`
  no longer re-exports the `_coi`, `_seq_const` ... pass names (import them
  from `opt.passes`); the public `lower.optimize` wrapper stays.

### A3: narrowing

- **Build:** narrowing passes in `zs/opt/narrow.py`, from A1's known bits
  and intervals, and from context (inside a select arm, the selector's
  value is known):
  - operations;
  - registers;
  - table indices: a table read whose index is an affine function of a
    narrow variable becomes a table on that variable;
  - compare and add chains on bounded indices.
- **Test:**
  - `zs-t/test_opt_narrow.py`, under `verify_passes`.
  - Fuzzing, A0b.
- **Validate on DES:**
  - Golden 1b: with Q3 fix 1b off and A3 on, there is no subtractor ahead
    of `SHIFT_T`. Check this in the emitted SV, with a grep or a structural
    test, and in B2's path report once B2 exists.
  - Q: rpc1 with fix 1b off and A3 on is within noise of q3-rpc1.
  - Golden 3b, its narrowing part.
  - L, E, Q and T.
- **Docs:** `optimizer.rst` gets the pass list. The roadmap's A3 row gets
  the result.

### A5a: next-value merging

- **Build:** a proc-level pass with these rules:
  - **Hold.** A register's next value on a path into a wait where it is
    never read is free, so it holds. This is Q3 fix 3c, generalized to
    every register and observe window.
  - **Load-or-step merging.** Next-value arms with the same value merge
    into one arm under the OR of their conditions.
  - **Enable extraction.** A hold arm becomes a clock enable.
- **Test:**
  - `zs-t/test_opt_next_value.py`: hand cases, including a register read
    in only some states.
  - `verify_passes`. Hold changes behavior only where the register isn't
    observed, so E uses the observe window as an assumption, and the
    sequential part is checked by L and by `proc/miter.py` on small cases.
- **Validate on DES:**
  - Golden 3c: with fix 3c off and A5a on, `cd` is load-or-step, and Q is
    within noise of q3-rpc1.
  - rpc4: count the merged arms.
  - L, E, Q and T.
- **Docs:** `optimizer.rst`. The roadmap's A5 row.

### A5b: invariants from port protocols

- **Build:**
  - From Z1b's protocol facts, produce candidate invariants. For example,
    a pin get's queue is empty at every edge when `ready` implies a take in
    the same cycle.
  - Prove each candidate with one induction step, using V1c's helper or a
    base and step pair in V1a sessions.
  - Use the proved invariants: elide the queue, and fold constant state.
  - A candidate that isn't proved is dropped and logged.
- **Test:**
  - `zs-t/test_opt_protocol.py`: a pin get, a queued get, a put with a
    stable source, and a counterexample case that must not be elided.
- **Validate on DES:**
  - Golden 2, queue part: with fix 2 off and A5b on, FF goes down by 121,
    and the get's `ready` is the wait flag.
  - L, including backpressure (`-full` and `-stream` benches), E, Q and T.
- **Docs:** `optimizer.rst` gets the protocol invariants and how to add a
  protocol.

### A5c: state narrowing, provenance and dead state

- **Build:**
  - **Provenance.** A register whose value is a function of registers
    that are stable while it waits is replaced by that function. This is
    Q3 fix 2's put item, generalized.
  - **State narrowing** from inductive ranges.
  - **Dead-state and zero-width elimination.**
- **Test:** `zs-t/test_opt_state.py`, under `verify_passes`, with
  induction proofs logged.
- **Validate on DES:**
  - Golden 2, put part: with fix 2 off and A5b and A5c on, FF = 136, and
    the 64-FF put register is gone.
  - Golden 3b, register part: the index tests are 1-bit flops, or the
    path is no longer.
  - L, E, Q and T.
- **Docs:** `optimizer.rst`.

### A2: word-level simplification

- **Build:** a fixpoint group in `zs/opt/simplify.py`:
  - CSE beyond hash-consing, reassociation, strength reduction;
  - simplification of compares, slices and concats;
  - select simplification, merging and lifting, and collapse of select
    chains;
  - table to LUT, and select to bitwise ops.

  Mux structure is chosen for LUT4 + PFUMX, behind a target option. The
  group runs both before and after scheduling.
- **Test:**
  - `zs-t/test_opt_simplify.py`, a case per rule, under `verify_passes`.
  - Fuzzing.
- **Validate on DES:**
  - The roadmap warns that yosys and ABC redo much of this. So Q is judged
    on post-place-and-route LUT4, not on term counts.
  - Measure rpc1, rpc4, rpc0-opt and q1-round with A2 on and off.
  - Keep each rule only if it wins on the corpus or on a unit case yosys
    misses. Record per rule in the A2 section of the results file.
  - L, E and T.
- **Docs:** `optimizer.rst` gets the rule list, with the ones measured
  useless dropped.

### A4: specialization on FSM state; bounded BDD

- **Build:**
  - Inside state *s*, the state register is a constant. Specialize
    next-state and output logic per state, then merge back.
  - Bounded BDD simplification and CSE, with a node budget.
- **Test:** `zs-t/test_opt_specialize.py`, under `verify_passes`.
- **Validate on DES:**
  - The roadmap's estimate is −50 to −150 LUT4 on rpc1, if Q3 leaves
    state-dependent terms. After A5a there may be few left. Measure, and if
    the gain is under noise, record that and leave A4 off by default for
    DES-like processes.
  - Also run it on fw-picorv32 if that packet's view is available. Its
    state machines are larger. That is a cross-check, not a gate.
  - L, E, Q and T.
- **Docs:** `optimizer.rst`, with the result in the roadmap's A4 row.

### G1 [owner]: Q3 point fixes, retired or kept

- **Do:** a table in `syn/results-algo.md` covering each Q3 fix:
  - Q and T with the fix on and the general pass off;
  - with the fix off and the pass on;
  - with both on.

  Propose for each fix either to retire it, or to keep it as a fast path
  that the pass must equal. Stop for the owner.
- **On a decision:**
  - Remove the retired fixes and their flags. (Owner chose instead: retired
    fixes off by default, flags kept; `run_q3_fix_on` turns them on.)
  - Keep a fw-des golden test that compares Q against the q3-rpc1 row.
  - Run L and U.
  - Update run-lowering-plan's Q3 notes.

### B1: ECP5 delay and area model

- **Build:**
  - `zs/proc/charact/`, a characterization flow. It writes one module for
    each op and width (add, compare, mux trees by selector bits, tables of
    up to 6 inputs, XOR trees, shifts), runs `synth_ecp5` and nextpnr on
    each (as `syn/pnr.py` does), and fits a regression.
  - The model is written as JSON for `proc/delay.py`'s `DelayModel`, and
    the fitted JSON is checked in.
  - A logical-effort or AIG-depth fallback for other targets.
  - Vendor tool output is not committed, only the fitted coefficients.
- **Test:**
  - `zs-t/test_delay_model.py`: loading the model and monotonicity in
    width.
  - The characterization flow itself is a dfm task, run by hand.
- **Validate on DES:**
  - Back-test on the critical paths from Q0–Q3: q1-iter, q2-rpc1, q3-rpc1,
    ref-ao and rpc4.
  - Target: within ±15% of nextpnr's critical path at speed 6.
  - Record the error per design. If it misses, try a fanout routing factor
    (roadmap §6) and record that too.
- **Docs:** `docs/delay_model.rst`, new: the flow, the fit, the error
  table.

### B2: timing report in source terms

- **Build:**
  - Extend `proc/timing.py` with B1's model. It gives the critical path
    per state and per stage, with slack against a period.
  - The report names source lines and variables (`run_i → SHIFT_T → cd →
    S-box`).
  - `EmitSV` can write the report next to the SV.
- **Test:** `zs-t/test_proc_timing.py`, which checks the path order on
  small processes.
- **Validate on DES:**
  - For q1-iter, q2-rpc1, q3-rpc1 and rpc4, the reported worst path starts
    and ends at the same registers as nextpnr's. Compare by hand, then
    record. Its delay is within B1's error.
  - The Q2 and Q3 results docs' hand-written path analyses are the
    reference.
- **Docs:** `docs/delay_model.rst` gets a section on reading the report.

### B4a: retiming of induction variables

- **Build:** a proc-level pass:
  - When code after a wait doesn't read an index, its step moves ahead of
    the wait (fix 1a, generalized).
  - A constant start moves ahead of the first wait (fix 3a).
  - Narrow values of the index computed from the index alone get
    registers of their own when B2 says the path is critical (fix 3b).
- **Test:** `zs-t/test_opt_retime_iv.py`, with sequential equivalence
  through `proc/miter.py` on small loops, and L-style cosim.
- **Validate on DES:**
  - Goldens 1a, 3a and 3b: with those fixes off and B4a on, rpc1's Fmax is
    within noise of q3-rpc1 (111.3 / 144.6 MHz), and B2's path no longer
    starts at the index adder.
  - rpc2, rpc4 and rpc8: Fmax recorded.
  - L, E, Q and T.
- **Docs:** `optimizer.rst`. The roadmap's B4 row gets the result.

### B3: SDC scheduler on the proc path

- **Build:**
  - A new local engine, `sdc`, beside `as-written` and `delay`, in
    `zs/proc/sched/sdc.py`.
  - Scheduling units are proc regions between awaits.
  - Difference constraints:
    - causality;
    - delay against the period, from B1;
    - I/O;
    - `tick` and crossing waits as fixed boundaries, unless the shape
      frees them;
    - backedges.
  - Feasibility goes through dv-solve's `dvs_diffcycle`, through the
    adapter. Whether its Python binding exists is a V1c question; if not,
    use a Python Bellman-Ford meanwhile.
  - Objective: register bits. It uses dv-solve's min-cost if V1c adds it,
    otherwise HiGHS through scipy, an optional dependency.
  - A period search, and an II search on top.
  - Reuse or retire `passes/sdc_schedule.py`. Decide here and record it
    (roadmap §6).
- **Test:**
  - `zs-t/test_proc_sched_sdc.py`: hand cases.
  - The `random`-engine-style schedule checks (A0b's driver), with `sdc`
    added to the engine list.
- **Validate on DES:**
  - Take fw_des with `rounds_per_cycle = 0` (no ticks), and the `sdc`
    engine at a target period equal to rpc1's, rpc2's and rpc4's measured
    periods.
  - The scheduler should pick about 1, 2 and 4 rounds a cycle. Record what
    it picks.
  - Q on each pick against the hand-ticked rpc-k rows. L: the
    `rtl-eq-*-rpc*` benches run on the `sdc` view (new `rtl-eq-sdc-*`
    benches; cycles a block may differ from the hand-ticked view, so these
    benches check results, not lockstep against rpc-k).
  - T.
- **Docs:** `docs/scheduling.rst`, new or extended. run-lowering-plan
  gets the engine. The roadmap's B3 row.

### C1: loop pipelining with II (Q4)

- **Build:**
  - Needs run-lowering P7's annotations: II on the `forever`, and unroll
    and register on the inner `for`.
  - Modulo-schedule the outer body at II with B3, with the backedge
    constraint `cycle(next) − cycle(read) < II`.
  - Unroll the inner loop, with a register per iteration.
  - Reuse `sprtl/pipeline.py`'s modulo scheduler where it fits. Decide and
    record.
  - The stall policy is a placeholder global enable until C2.
- **Test:** `zs-t/test_proc_pipeline.py`: a 2- and a 4-stage loop, II = 1
  and 2, under fuzzed backpressure in cosim.
- **Validate on DES:** this is ppa-plan Q4.
  - New views `fw_des` pipelined, and benches `rtl-eq-*-pipe*`:
    - full rate;
    - random backpressure;
    - a mixed-direction stream with no drain.
  - Owner's choice (C1.4): results, not lockstep, against des_ao_rv,
    plus a rate check (`+rate_check=L` in tests/eq/des_rv_eq_tb.sv: no
    gaps, req_ready never drops, last response by cycle N + L + 2).
    Done: view `rtl-emit-rpc0-pl` (II 1, latency 4), `dfm run rtl-eq-pl`
    (random backpressure on a mixed-direction stream; full rate with the
    rate check, which also shows the mixed stream does not drain).
  - `syn-algo` gets the pipelined rows and ref-po / ref-po-ff.
    Done (C1.6): `rtl-emit-rpc0-pl9` (no fw_latency; stages cut by ecp5-s6
    at 9 ns, 15 stages), `syn-algo-rpc0-pl9-pnr`: 4889 LUT4 + 2010 FF,
    116.0 / 146.8 MHz, 2669 cycles for 2652 blocks. vs ref-po-ff (fair,
    FIFO-free) area 0.73x (pass), Fmax 0.81x (miss); vs ref-po 1.20x,
    0.90x. Critical path: the get handshake and stage 0's buffer-or-pins
    select before the first round, which the delay model does not cost
    (C2); the SV carries the whole request through 14 stages (C3).
    `fw_latency` alone does not balance stages (rpc0-pl: all rounds in
    stage 1; its yosys did not finish), so give a period.
  - Target: the ppa-plan §2 pipelined row (LUT4 + FF ≤ 1.1× perf_opt
    wrapped, Fmax ≥ 0.9×). Expected about 3600–4200 LUT4 + 1820 FF.
  - L, E (per stage), Q and T. The optimizer on a pipelined netlist relies
    on A6b.
- **Docs:**
  - `docs/pipelining.rst`, new. Done (C1.7), linked from the index and
    `docs/scheduling.rst`.
  - ppa-plan Q4 status (done, C1.7); results are in `syn/results-algo.md`
    "C1" rather than a separate `syn/results-q4.md`.
  - The des-abstraction §4 pipelined row is settled.

### C2: stall and controller generation

- **Build:**
  - A policy per pipeline: a global enable, bubble-collapsing valid/ready,
    or skid buffers at chosen boundaries, with flop or skid options on
    I/O.
  - The choice is made from a goal and B1: the enable's fanout against the
    skid area.
  - Uses process-synthesis D2's controller library.
- **Test:**
  - SBY proofs of each controller template at small parameters, as D2
    plans.
  - Cosim with random backpressure.
- **Validate on DES:**
  - Q4's stall comparison (ppa-plan §6). Pipelined fw_des with each policy:
    Q, and Fmax against the enable's fanout of about 1800 FF.
  - L with backpressure, and the mixed-direction no-drain bench.
- **Docs:** `docs/pipelining.rst`, policies. `syn/results-q4.md`.

### C3: register minimization and cross-stage rewrites

- **Build:**
  - Register combining across stages.
  - After unrolling, constant propagation per stage (A2 + A3) folds
    `rotate_k ∘ PC2` into one permutation of wires (des-abstraction §3.3).
    It is a general rule, not a DES rule: a constant permutation composed
    with a constant permutation.
- **Test:** `zs-t/test_opt_regmin.py`, under `verify_passes`.
- **Validate on DES:**
  - On the pipelined view: about 128 fewer LUT inputs from the folded
    rotations. Check that the key path per stage is wires plus the
    direction mux.
  - The FF count against C1's.
  - L, E, Q and T.
- **Docs:** `optimizer.rst`. des-abstraction §3.3's "known optimization" is
  marked done.

### B4b: Leiserson-Saxe retiming

- **Build:**
  - Retiming at minimum period, then minimum area, on pipelined netlists.
  - Only registers marked free move. Architectural, port-visible registers
    don't.
- **Test:**
  - Sequential equivalence on small cases: `proc/miter.py`, or E4 when it
    exists.
  - Cosim.
- **Validate on DES:** the pipelined view with unbalanced stages, made
  with C1 by an off-by-one unroll boundary. B4b gives back the balanced
  Fmax. L, Q and T.
- **Docs:** `docs/pipelining.rst`.

### D1: shape from a goal (Q5, Q6)

- **Build:**
  - A search over shapes: rounds per cycle, unroll, II, stages and stall
    policy.
  - B1 and B2 give the estimates; B3, C1 and C2 build the shapes.
  - It outputs a Pareto curve (area against rate and period) and a pick.
  - The flow takes a goal (`period`, `rate`) in `flow.yaml`.
  - The `rounds_per_cycle` param stays as the explicit override
    (des-abstraction D-d).
- **Test:** `zs-t/test_shape_search.py` on a small 4-round loop: the pick
  is on the curve and meets the goal.
- **Validate on DES:** this is ppa-plan Q5 and Q6.
  - Q5: the curve from the search, against place-and-route of unroll 1, 2,
    4, 8 and 16, registered and not.
  - Q6's exit: the goal matching ref-ao picks a shape at or below ref-ao
    on the curve, and likewise for ref-po.
  - Place-and-route spot checks at the picks.
  - L on each picked shape.
- **Docs:**
  - ppa-plan Q5 and Q6 status, and `syn/results-q5.md` and
    `syn/results-q6.md`.
  - `docs/shapes.rst`.
  - The roadmap's open question on how D1 exposes the curve is answered.

### D2: resource sharing and binding

- **Build:** share mutually exclusive operators and tables across states
  and arms. Exclusivity comes from FSM states (A4). This generalizes
  `shiftshare.py`.
- **Validate on DES:**
  - No regression: L, Q and T. DES shares one round already, so little gain
    is expected. Record it.
  - The real consumer is fw-picorv32 and other IP. Run there when
    available.
- **Test and docs:** as A4.

### D3: optimization across processes

- Not testable on DES: D-e makes it one `run()`, not a network. Its
  validation is process-synthesis's S-step designs. This plan lists it
  only so that §0 is complete.
- **DES gate:** no regression: L, Q and T.

### E4: unbounded sequential equivalence

- **Build:**
  - k-induction of the optimized netlist against the netlist before
    optimization, through V1c's induction helper.
  - sby/abc pdr as a cross-check.
- **Validate on DES:**
  - Prove rpc1-opt against rpc1, and rpc4-opt against rpc4, unbounded.
  - Try rpc0-opt against rpc0 with a budget, and record the result.
  - This complements L's 2652-request lockstep.
- **Docs:** `docs/solving.rst`.

## §4 Docs map

| Doc | Repo | Created or changed by |
|---|---|---|
| this file (status, §0) | fw-des | every step |
| `syn/results-algo.md` | fw-des | every step with a DES gate |
| `ppa-plan.md` §0, `syn/results-q4..q6.md` | fw-des | A6c, C1, C2, D1 |
| `des-abstraction.md` §3.3, §4 | fw-des | C1, C3 |
| README (flows) | fw-des | P0, C1, D1 |
| `docs/design/synthesis-algorithms-roadmap.md` | fw-hdl | the status line or measured numbers for each item, as it lands |
| `docs/design/opt-ir.md` | fw-hdl | Z1a, Z1b, Z1d |
| `docs/design/dv-solve-requests.md` | fw-hdl | V1c |
| `docs/design/run-lowering-plan.md` | fw-hdl | G1, B3, C1 |
| `docs/design/process-synthesis.md` | fw-hdl | X1 (S9), C2 (D2) |
| `docs/solving.rst` | zuspec-synth | V1a, V1b, E4 |
| `docs/optimizer.rst` | zuspec-synth | A0a–c, Z1c, A1, A2–A6, B4, C3 |
| `docs/delay_model.rst` | zuspec-synth | B1, B2 |
| `docs/scheduling.rst` | zuspec-synth | B3 |
| `docs/pipelining.rst` | zuspec-synth | C1, C2, B4b |
| `docs/engines.rst` | zuspec-synth | X1 |
| `docs/shapes.rst` | zuspec-synth | D1 |
| AGENTS.md | zuspec-synth | V1b (no direct pysat), A0a (passes under `verify_passes`) |

Each new `.rst` file is added to zuspec-synth's `docs/index.rst` toctree.

## §5 Open, for the owner

- **Where the adapter lives.** The plan puts it in `zuspec.synth.solve`
  (V1a), and moves it to its own package only when a second consumer
  needs it.
- **V1c's requests to dv-solve:** who takes them, and what to do while
  they are open. The plan uses the bit-vector fallback in the meantime.
- **The noise band.** §2.2's 5% threshold, and whether one QoR seed set is
  enough for a step that changes nothing structural.
- **Z1a's design**, before Z1b.
- **Defaults:** A6c (`optimize` on) and G1 (the Q3 fixes).
- **XLS in CI** (X1).
