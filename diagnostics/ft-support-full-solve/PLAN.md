# Full sparse-unit-BTRAN solve implementation plan

> Execute inline using executing-plans, final fresh read-only reviewer. User explicitly requested execution; no confirmation gate.

**Goal:** Measure whole runtime solve of unchanged delivered SparseRoute against same latest FT with it disabled, preserve numerical trajectory/safeguards/tolerances.
**Architecture:** Owned immutable historical kernel/snapshot/input, process-local byteexact route; audit-only recomputation+memory probes; shared worker and role flags, 6full audits then 4plain processes.
**Tech:** Julia1.13/ARM64/OpenBLAS1thread, Python lock/pin/acceptance runner.
**Spec:** README.md and user's current instruction.

## Global constraints
No production edits, no extra experiment, no timeouts/retry; all FDlocks; snapshot/kernel/prototype byteexact. Same options/precision/input in arms. Warmup fullafiro+100input outside time. Original native policies, guards and final certification retained.

## Review focus
- Broad real trajectory coverage beyond14DSE states: every unit output/work/capture native oracle + full trace+guard+state endpoints.
- Refactor/copy/ownership: original atomic refactor, route invalidation exact, weak contexts and payloadvsreachable memory separately.
- Audits cannot contaminate plain: flags/constants, no oracle buffers/module/Trace in plain; negative Python acceptance.
- Numerical report preservation: before acceptance/metadata, salvage independently; never retry failed/nonoptimal solve.
- Correct denominator: R1C1C2R2 whole solve, fresh processes1thread, metadata/fallback/GCcompile included, no kernel extrapolation.

## Tasks
- [ ] Own inputs/kernel/snapshot and pin all original stored-state proof and transitive inverse dependencies; verify rootbaseline unchanged.
- [ ] Acceptance/order/flags/report tests RED→GREEN for new harness; unchanged prototype tests pinned. Audit oracle smoke covers both modes before runtime.
- [ ] Freeze scripts/docs and fresh read-only review before full run. 6audits exact prior/current;4plain only after successful audit gates.
- [ ] Independently verify all pins/reports/own-audit and recorded trajectory comparisons; Czech interpretation/final-verification/resources/work/memory; fresh final review. No commit/push.
