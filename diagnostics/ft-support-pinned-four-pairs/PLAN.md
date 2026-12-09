# Physically pinned four pairs implementation plan

> Execute inline using executing-plans; user explicitly requested eight fresh whole solves and Windows physical-core verification. Isolated diagnostics, no production integration/commit.

Goal: compare original and optimized SparseRoute R1C1 C2R2 R3C3 C4R4 with the SAME proven Windows high-performance logical processor.
Architecture: unchanged previous worker/kernel/snapshot/input/audit evidence; exclusive inherited suite locks. Guest affinity fixed for solver threads to one vCPU plus a temporary privileged Windows guardian that identifies its real VP thread, pins ONLY that thread, records original affinity, verifies Windows execution and restores the original mask on exit. Fail closed before any whole solve if actual binding cannot be proven. No power/priority/security configuration changes.
Spec: current user request and ft-support-four-pairs README/settings. Same controls/tolerances/precision/trajectory proof and exact own-audit final gates; no new internal tracing in plain.

- [ ] Inspect Windows permission/model; read-only UAC capability probe, no affinity changes (done; unprivileged access denied, elevated temporary debug access works).
- [ ] Verify guest vCPU↔host VP thread with short non-LP pulse/calibration; pin one fixed EfficiencyClass1 Windows core, read back mask and verify actual Windows scheduling. Review guardian privileges, restore and ownership before changing any affinity.
- [ ] Freeze sources/tests/previous pins and acceptance/order/FD/no-retry/guard evidence gates. Preserve all old reports. Eight fresh separate plain Julia processes,1Julia/BLAS,unchanged full warmup,Inf/maxInt; all discovery/maintenance/GC/compile costs inside JS.solve.
- [ ] Four reversed pairs with same physical core and verification throughout every solve. Report monitor overhead, rest of host load, effective performance and CPU binding failures without retry.
- [ ] Recompute all raw comparisons/timing/resource/statistics, verify all pins/root/locks/affinity restore. Czech interpretation/final verification; independent review. No claim to unrecorded plain intermediate decisions.

Review focus: a successful guest taskset is NOT physical proof; stale IDs or UAC permissions cannot pass; original Windows thread mask must be retained/restored even on failures; only controlled VP thread may change, no entireVM restriction; preserve numeric reports on diagnostic failure, no running-child abandonment; hardware core remains shared, not reserved.
