# Adaptive FTRAN Implementation Plan

> Execute inline with writing-plans, executing-plans and TDD; user explicitly authorized prototype, stored-state verification and two full reversed physical-core pairs. Spec: README.md and latest user instruction. No additional approval gate or production changes.

**Goal:** Reduce unnecessary FTRAN arithmetic independently per RHS while preserving every control, tolerance and numerical trajectory.
**Architecture:** Owned byteexact historical snapshot/kernel; process-local overrides of lower, upper-finish and paired kernel only. Original clones are oracle/fallback. Existing U invariant; weak immutable L proof. Windows guardian copied with only suite path changes.
**Tech:** Julia1.13/Float64 ARM64, Python3 harness, native Windows guardian/ETW.

## Global constraints / review focus

- Positive/negative zero and subnormal/overflow/nonfinite semantics; no tiny-value dropping.
- L read-only ownership, U invalidation, copy/refactor/failed-update; no stale truth or retained factor.
- Alias/in-place/unsupported precision/environment must use unchanged original paths.
- Pair RHS independent; prepared spike/cache lifecycle unchanged; both outputs and scratch exact.
- All locks inherited, new started markers prevent retries, same actual Windows core/restoration verified.

### Task 1: isolated numeric stage prototype
- [ ] Write small numerical/route tests first; original scaffold must preserve numbers but fail work-elimination assertion (real RED).
- [ ] Implement exact-zero stage helpers and source-inverse installation; prove GREEN, Float32 fallback, signed-zero/nonfinite/underflow/alias and invalidation.
- [ ] Review counts, scans, owned metadata and cold/hot allocations.

### Task 2: stored runtime replay and full trajectory
- [ ] Reuse14 canonical payloads under exact owned kernel. No new LP for captures. Verify both RHS/spike/output before timing, two reversed state/arm passes, cold/hot resource report.
- [ ] Clone worker only for new overlay/reset/report/oracle integration; smoke afiro/sc50a both arms and one complete runtime audit each. Persist numeric outcome first. Require exact event/guard/state80+end/count/final vs history/each other, original feasibility/certificate true, factory actualdirect/native and nofallback.
- [ ] Independent fresh-context numerical/work/memory review before plain timing; fix blockers with tests before source freeze.

### Task 3: same-core whole solve measurement
- [ ] Prepare copied native guardian with new suite path, preserve all old files. Native mapping two pulses+postpin, Windows CPU12 highestclass; freeze all sources/references/input and publish launch gate.
- [ ] Four separate R1C1C2R2 plain processes, guestCPU2/WindowsCPU12. Include all adapter costs; no work/oracle/Trace in timed region. Exact final own-audit and continuous binding/ETW checks.
- [ ] Stop/drain guardian after child end, exact restore mask, verify launch exits and locks free.

### Task 4: evidence and delivery
- [ ] Summarize4new times/percentages/means, both blocks, GCcompileallocbytesRSS/owned metadata, work/reuse/fallbacks. Compare no historical times as performance baseline.
- [ ] Reverify all pins/production/input/comparison/physical CSV and restore; independent final review, Czech interpretation+finalverification+artifact seal. No commit/push/integration.
