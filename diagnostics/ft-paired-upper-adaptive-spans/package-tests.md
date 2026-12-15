# Obecná sada JSimplexu

Běh nad nezměněným `src/` a `test/` z `0e1dec2c` skončil s 510 299
úspěšnými kontrolami a 256 selháními. Doba hlavní sady byla 144 min 32 s.
Soubor `test/runtests.jl` po selhání hlavní sady nepokračoval samostatnými
soubory za jejím koncem. Adaptivní varianta je samostatný experiment
v `diagnostics/`, který tento příkaz nenačítá.

Pro běh v Julii 1.13.0 byla v dočasné složce použita kopie původních
`src/` a `Project.toml` a existující `Manifest.toml` z
`diagnostics/ft-ftran-history-integrated/snapshot/`. Obsah zdrojů byl
ověřen příkazem `diff -qr`. Běh proběhl před časovanými páry.

```sh
OPENBLAS_NUM_THREADS=1 julia --startup-file=no --project=/tmp/ft-adaptive-spans/project test/runtests.jl
```

| Soubor v test/ a řádek | Název testu | Počet selhání |
|---|---|---:|
| [propagation_negative_division_allocation_tests.jl:57](../../test/propagation_negative_division_allocation_tests.jl#L57) | Negated candidates preserve representability, zero signs and contradictions | 3 |
| [propagation_negative_division_allocation_tests.jl:73](../../test/propagation_negative_division_allocation_tests.jl#L73) | Negated candidates preserve representability, zero signs and contradictions | 1 |
| [propagation_negative_division_allocation_tests.jl:74](../../test/propagation_negative_division_allocation_tests.jl#L74) | Negated candidates preserve representability, zero signs and contradictions | 1 |
| [propagation_equal_activity_denominator_allocation_tests.jl:71](../../test/propagation_equal_activity_denominator_allocation_tests.jl#L71) | Stored activity precision is preserved under lower ambient precision | 4 |
| [propagation_equal_activity_denominator_allocation_tests.jl:72](../../test/propagation_equal_activity_denominator_allocation_tests.jl#L72) | Stored activity precision is preserved under lower ambient precision | 4 |
| [propagation_equal_activity_denominator_allocation_tests.jl:128](../../test/propagation_equal_activity_denominator_allocation_tests.jl#L128) | Propagation avoids general equal-denominator activity subtraction | 3 |
| [propagation_equal_activity_denominator_allocation_tests.jl:130](../../test/propagation_equal_activity_denominator_allocation_tests.jl#L130) | Propagation avoids general equal-denominator activity subtraction | 3 |
| [propagation_equal_sum_denominator_allocation_tests.jl:39](../../test/propagation_equal_sum_denominator_allocation_tests.jl#L39) | Stored sum precision is preserved under lower ambient precision | 4 |
| [propagation_equal_sum_denominator_allocation_tests.jl:40](../../test/propagation_equal_sum_denominator_allocation_tests.jl#L40) | Stored sum precision is preserved under lower ambient precision | 4 |
| [propagation_equal_candidate_denominator_allocation_tests.jl:56](../../test/propagation_equal_candidate_denominator_allocation_tests.jl#L56) | Shared candidate denominators preserve stored precision gates | 8 |
| [propagation_equal_candidate_denominator_allocation_tests.jl:57](../../test/propagation_equal_candidate_denominator_allocation_tests.jl#L57) | Shared candidate denominators preserve stored precision gates | 8 |
| [propagation_equal_candidate_denominator_allocation_tests.jl:128](../../test/propagation_equal_candidate_denominator_allocation_tests.jl#L128) | Propagation avoids general shared-denominator candidate subtraction | 3 |
| [propagation_equal_candidate_denominator_allocation_tests.jl:130](../../test/propagation_equal_candidate_denominator_allocation_tests.jl#L130) | Propagation avoids general shared-denominator candidate subtraction | 3 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:17](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L17) | Equal quotient denominators preserve incremental propagation | 3 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:18](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L18) | Equal quotient denominators preserve incremental propagation | 3 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:14](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L14) | Equal quotient denominators preserve incremental propagation | 3 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:44](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L44) | Shared quotient denominators preserve stored precision gates | 20 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:45](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L45) | Shared quotient denominators preserve stored precision gates | 20 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:133](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L133) | Propagation avoids general shared-denominator candidate division | 15 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:135](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L135) | Propagation avoids general shared-denominator candidate division | 27 |
| [propagation_equal_quotient_denominator_allocation_tests.jl:134](../../test/propagation_equal_quotient_denominator_allocation_tests.jl#L134) | Propagation avoids general shared-denominator candidate division | 12 |
| [propagation_shared_fixed_sums_allocation_tests.jl:60](../../test/propagation_shared_fixed_sums_allocation_tests.jl#L60) | Shared fixed sums preserve stored precision and cancellation | 8 |
| [propagation_shared_fixed_sums_allocation_tests.jl:61](../../test/propagation_shared_fixed_sums_allocation_tests.jl#L61) | Shared fixed sums preserve stored precision and cancellation | 8 |
| [propagation_equal_row_bounds_allocation_tests.jl:82](../../test/propagation_equal_row_bounds_allocation_tests.jl#L82) | Row-bound comparison respects stored BigFloat precision | 6 |
| [propagation_equal_row_bounds_allocation_tests.jl:83](../../test/propagation_equal_row_bounds_allocation_tests.jl#L83) | Row-bound comparison respects stored BigFloat precision | 6 |
| [propagation_zero_endpoint_negation_allocation_tests.jl:82](../../test/propagation_zero_endpoint_negation_allocation_tests.jl#L82) | Tiny nonzero row endpoints do not become zero during subtraction | 8 |
| [propagation_zero_endpoint_negation_allocation_tests.jl:83](../../test/propagation_zero_endpoint_negation_allocation_tests.jl#L83) | Tiny nonzero row endpoints do not become zero during subtraction | 8 |
| [propagation_zero_endpoint_negation_allocation_tests.jl:84](../../test/propagation_zero_endpoint_negation_allocation_tests.jl#L84) | Tiny nonzero row endpoints do not become zero during subtraction | 8 |
| [propagation_zero_endpoint_negation_allocation_tests.jl:85](../../test/propagation_zero_endpoint_negation_allocation_tests.jl#L85) | Tiny nonzero row endpoints do not become zero during subtraction | 8 |
| [propagation_zero_total_negation_allocation_tests.jl:88](../../test/propagation_zero_total_negation_allocation_tests.jl#L88) | Tiny exact activity totals remain nonzero at lower working precision | 8 |
| [propagation_zero_total_negation_allocation_tests.jl:90](../../test/propagation_zero_total_negation_allocation_tests.jl#L90) | Tiny exact activity totals remain nonzero at lower working precision | 8 |
| [propagation_unit_division_allocation_tests.jl:41](../../test/propagation_unit_division_allocation_tests.jl#L41) | Propagation candidate conversion retains exactness and zero signs | 3 |
| [propagation_unit_division_allocation_tests.jl:57](../../test/propagation_unit_division_allocation_tests.jl#L57) | Propagation candidate conversion retains exactness and zero signs | 1 |
| [propagation_unit_division_allocation_tests.jl:58](../../test/propagation_unit_division_allocation_tests.jl#L58) | Propagation candidate conversion retains exactness and zero signs | 1 |
| [propagation_zero_difference_allocation_tests.jl:54](../../test/propagation_zero_difference_allocation_tests.jl#L54) | Zero subtraction retains exact conversion and normalized zero | 1 |
| [simplex_phase_one_completion_tests.jl:52](../../test/simplex_phase_one_completion_tests.jl#L52) | Partially feasible crash basis is extended without slack restart | 1 |
| [simplex_phase_one_completion_tests.jl:53](../../test/simplex_phase_one_completion_tests.jl#L53) | Partially feasible crash basis is extended without slack restart | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float32, interval=nothing | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float32, interval=1 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float32, interval=2 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float32, interval=3 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float32, interval=20 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float64, interval=nothing | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float64, interval=1 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float64, interval=2 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float64, interval=3 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | Float64, interval=20 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | BigFloat, interval=nothing | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | BigFloat, interval=1 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | BigFloat, interval=2 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | BigFloat, interval=3 | 1 |
| [solver_tests.jl:487](../../test/solver_tests.jl#L487) | BigFloat, interval=20 | 1 |
| [solver_tests.jl:495](../../test/solver_tests.jl#L495) | Phase-I roundoff cannot prove infeasibility | 1 |
| [solver_tests.jl:496](../../test/solver_tests.jl#L496) | Phase-I roundoff cannot prove infeasibility | 1 |
| [numeric_type_tests.jl:245](../../test/numeric_type_tests.jl#L245) | Numeric type stability | 1 |
| [moi/result_tests.jl:319](../../test/moi/result_tests.jl#L319) | MOI recession status follows numeric certification | 1 |
| [moi/result_tests.jl:320](../../test/moi/result_tests.jl#L320) | MOI recession status follows numeric certification | 1 |
