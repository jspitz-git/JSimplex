# Sparse-support overhead implementation plan

> Execute inline per systematic-debugging/writing-plans/executing-plans; final fresh read-only reviewer.

Goal: identify actual-time support costs, implement minimum evidenced fixes, preserve original safeguards/tolerances/trajectory and measure whole solve.
Spec: README and user request. Same historical baseline/configuration as delivered full-solve, root unchanged.

- [ ] Phase1 profile: add inverse-proven stage clocks to exact original SparseRoute; exclusive whole runtime profile, original trace/guards/state/final exact. Distinguish stage inclusion/exclusion and profiling perturbation; record numerical report first.
- [ ] Phase2 select explicit hypotheses from profile and work/bytes, ledger tradeoffs. Separate buffer reuse from hot-path support changes in targeted tests, no speculative policy/tolerance changes.
- [ ] Phase3 targeted failing tests then minimum candidate; float32 native fallback, signed zeros/nonfinite/retry/aliases, dense fallback, epoch/ownership/copy/refactor invalidation and capacity bounds, savedstates14 and sequential replacements. Review new work/memory versus baseline.
- [ ] Phase4 freeze candidates/runner, Python acceptance gates; original/candidate full audits with every unit native replay and original update oracles, endpoints/events/2residualguards/states80end against delivered source and across variants.
- [ ] Phase5 four fresh whole solves R1C1C2R2, all overhead included, no additional numerical reruns; independent source/input/proof/comparison and resources verification, Czech report/final review. No production edit/commit/push.

Ruling: isolated owned snapshot/source directory protects root and previous suites; no git worktree needed. Profile first is an authorized new evidence-gathering solve, not retry of a numerical failure. Full production test suite irrelevant to unchanged production; targeted numerical and full audit gates apply.
