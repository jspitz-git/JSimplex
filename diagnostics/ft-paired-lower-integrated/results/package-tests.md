# Testy balíku při integraci seznamu L

Hlavní blok `JSimplex` v `test/runtests.jl` měl 510 299 úspěšných a 256
neúspěšných kontrol. Všech 256 selhání jsem samostatně reprodukoval
bez experimentálního prototypu na výchozím commitu `e410a282`.
Při porovnání názvů, souborů, řádků a četností se shodovalo všech
57 kombinací. Testy balíku nepoužívají experimentální vstupy FT.
Soubory `src/`, `test/` ani `Project.toml` se při integraci nezměnily.

Po selhání hlavního bloku jsem samostatně spustil zbývající soubory
z řádků 488–516. Zde prošlo 220 794 kontrol a 12 selhalo. Tyto případy
se také shodovaly se samostatnou kontrolou původního commitu. Dohromady
prošlo 731 093 kontrol a 268 selhalo. Žádné z těchto selhání jsem
neopravoval v rámci integrace FT.

Použil jsem Julii 1.13.0 na ARM64 a dočasné prostředí s kořenovým
`Project.toml`, odkazem na zdroje balíku a souborem `Manifest.toml`
z `diagnostics/ft-ftran-history-integrated/snapshot`. Pro kontrolní
běhy jsem ze stejného commitu vybalil pouze zdroje, testy a projekt
a přidal tentýž manifest závislostí.

| Skupina | Selhání v pracovní kopii | Samostatně na e410a282 |
|---|---:|---:|
| Zpřesňování mezí, řádky 316–342 souboru `test/runtests.jl` | 234 | 234 |
| Dokončení první fáze a `solver_tests.jl` | 19 | 19 |
| Nejednoznačnosti metod a certifikace neomezenosti v MOI | 3 | 3 |
| Dodatečně spuštěné testy vah, duálních porovnání a skalárů pivotu | 12 | 12 |

Pro samostatnou kontrolu druhé skupiny se používá také definice
`RecordingSimplexLogger` ze začátku `simplex_workspace_tests.jl`.
Ve třetí skupině jsem spustil dotčenou kontrolu nejednoznačností
a test certifikace s jeho pomocnou funkcí.

## Jednotlivé neúspěšné kontroly

| Soubor pod `test/` | Test | Řádky | Počet v každé verzi |
|---|---|---|---:|
| `generic_dual_comparisons_tests.jl` | Whole dual comparisons Float32 | 628 | 1 |
| `generic_dual_comparisons_tests.jl` | Whole dual comparisons Float64 | 628 | 1 |
| `generic_dual_comparisons_tests.jl` | Whole dual comparisons Rational{Int64} | 628 | 1 |
| `generic_pivot_scalars_tests.jl` | Pivot scalars correctness Float32 | 585 | 2 |
| `generic_pivot_scalars_tests.jl` | Pivot scalars correctness Float64 | 585 | 2 |
| `generic_pivot_scalars_tests.jl` | Pivot scalars correctness Rational{Int64} | 585 | 2 |
| `generic_weight_constants_tests.jl` | Weight constants correctness Float32 | 311 | 1 |
| `generic_weight_constants_tests.jl` | Weight constants correctness Float64 | 311 | 1 |
| `generic_weight_constants_tests.jl` | Weight constants correctness Rational{Int64} | 311 | 1 |
| `moi/result_tests.jl` | MOI recession status follows numeric certification | 319, 320 | 2 |
| `numeric_type_tests.jl` | Numeric type stability | 245 | 1 |
| `propagation_equal_activity_denominator_allocation_tests.jl` | Propagation avoids general equal-denominator activity subtraction | 128, 130 | 6 |
| `propagation_equal_activity_denominator_allocation_tests.jl` | Stored activity precision is preserved under lower ambient precision | 71, 72 | 8 |
| `propagation_equal_candidate_denominator_allocation_tests.jl` | Propagation avoids general shared-denominator candidate subtraction | 128, 130 | 6 |
| `propagation_equal_candidate_denominator_allocation_tests.jl` | Shared candidate denominators preserve stored precision gates | 56, 57 | 16 |
| `propagation_equal_quotient_denominator_allocation_tests.jl` | Equal quotient denominators preserve incremental propagation | 14, 17, 18 | 9 |
| `propagation_equal_quotient_denominator_allocation_tests.jl` | Propagation avoids general shared-denominator candidate division | 133, 134, 135 | 54 |
| `propagation_equal_quotient_denominator_allocation_tests.jl` | Shared quotient denominators preserve stored precision gates | 44, 45 | 40 |
| `propagation_equal_row_bounds_allocation_tests.jl` | Row-bound comparison respects stored BigFloat precision | 82, 83 | 12 |
| `propagation_equal_sum_denominator_allocation_tests.jl` | Stored sum precision is preserved under lower ambient precision | 39, 40 | 8 |
| `propagation_negative_division_allocation_tests.jl` | Negated candidates preserve representability, zero signs and contradictions | 57, 73, 74 | 5 |
| `propagation_shared_fixed_sums_allocation_tests.jl` | Shared fixed sums preserve stored precision and cancellation | 60, 61 | 16 |
| `propagation_unit_division_allocation_tests.jl` | Propagation candidate conversion retains exactness and zero signs | 41, 57, 58 | 5 |
| `propagation_zero_difference_allocation_tests.jl` | Zero subtraction retains exact conversion and normalized zero | 54 | 1 |
| `propagation_zero_endpoint_negation_allocation_tests.jl` | Tiny nonzero row endpoints do not become zero during subtraction | 82, 83, 84, 85 | 32 |
| `propagation_zero_total_negation_allocation_tests.jl` | Tiny exact activity totals remain nonzero at lower working precision | 88, 90 | 16 |
| `simplex_phase_one_completion_tests.jl` | Partially feasible crash basis is extended without slack restart | 52, 53 | 2 |
| `solver_tests.jl` | BigFloat, interval=1 | 487 | 1 |
| `solver_tests.jl` | BigFloat, interval=2 | 487 | 1 |
| `solver_tests.jl` | BigFloat, interval=20 | 487 | 1 |
| `solver_tests.jl` | BigFloat, interval=3 | 487 | 1 |
| `solver_tests.jl` | BigFloat, interval=nothing | 487 | 1 |
| `solver_tests.jl` | Float32, interval=1 | 487 | 1 |
| `solver_tests.jl` | Float32, interval=2 | 487 | 1 |
| `solver_tests.jl` | Float32, interval=20 | 487 | 1 |
| `solver_tests.jl` | Float32, interval=3 | 487 | 1 |
| `solver_tests.jl` | Float32, interval=nothing | 487 | 1 |
| `solver_tests.jl` | Float64, interval=1 | 487 | 1 |
| `solver_tests.jl` | Float64, interval=2 | 487 | 1 |
| `solver_tests.jl` | Float64, interval=20 | 487 | 1 |
| `solver_tests.jl` | Float64, interval=3 | 487 | 1 |
| `solver_tests.jl` | Float64, interval=nothing | 487 | 1 |
| `solver_tests.jl` | Phase-I roundoff cannot prove infeasibility | 495, 496 | 2 |
