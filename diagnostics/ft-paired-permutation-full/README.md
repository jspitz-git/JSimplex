# Sloučená permutace a uložení spike na celém medium.mps při FT/240

Varianta `fused` snížila v obou obrácených párech čas permutace se spike
o 56,56 a 58,56 s a čas párového FTRANu o 53,05 a 55,02 s.
Celé řešení bylo rychlejší o 8,49 a 54,20 s. Průměrná úspora 31,34 s
(0,84 %) je méně jistá než úspora v párovém FTRANu.
Doporučuji kandidáta k integraci do experimentálního prototypu.

## Časy v pořadí měření

Všechny časy jsou v sekundách. Permutace včetně uložení spike je součástí
párového FTRANu, který je zahrnut v čase řešení. Zahřátí je samostatné.
Čas GC je součástí řešení.

| Pár | Varianta | Permutace se spike | Párový FTRAN | Mimo párový FTRAN | Řešení | GC | Zahřátí |
|---|---|---:|---:|---:|---:|---:|---:|
| 1 | [Prototyp](results/medium-reference-1.toml) | 132,20 | 611,28 | 3 106,71 | 3 718,00 | 141,71 | 28,56 |
| 1 | [fused](results/medium-fused-1.toml) | 75,64 | 558,23 | 3 151,28 | 3 709,51 | 145,67 | 26,31 |
| 2 | [fused](results/medium-fused-2.toml) | 75,43 | 564,35 | 3 146,95 | 3 711,30 | 149,36 | 26,28 |
| 2 | [Prototyp](results/medium-reference-2.toml) | 133,99 | 619,37 | 3 146,12 | 3 765,50 | 146,46 | 26,21 |

Změny se počítají z nezaokrouhlených údajů jako kandidát minus reference.
Procenta v posledním sloupci jsou vztažená k průměru referencí.

| Úsek | Změna v 1. páru | Změna ve 2. páru | Průměr reference | Průměr fused | Změna průměru |
|---|---:|---:|---:|---:|---:|
| Permutace se spike | −42,78 % | −43,70 % | 133,09 s | 75,53 s | −43,25 % |
| Párový FTRAN | −8,68 % | −8,88 % | 615,33 s | 561,29 s | −8,78 % |
| Celé řešení | −0,23 % | −1,44 % | 3 741,75 s | 3 710,40 s | −0,84 % |

Cena permutace se spike klesla z 769,80 na 436,89 µs na volání,
párový FTRAN z 3 559,05 na 3 246,49 µs. Oba úseky byly rychlejší
ve všech osmi oknech obou párů. Prvních sedm oken obsahuje každé
24 000 volání, poslední 4 891. Úspora permutace se spike v jednotlivých
oknech byla 41,61 až 44,96 %. U celého párového FTRANu vyšlo v prvním
okně 13,32 a 15,32 %, v posledním 5,54 a 6,05 %.

Zbytek párového FTRANu zdražil o 3,50 a 3,53 s. Mimo párový FTRAN
přibylo v prvním páru 44,57 s a ve druhém jen 0,83 s. To vysvětluje
rozdíl v celkové úspoře. Dvě reference se lišily o 47,50 s, oba kandidáti
o 1,79 s. Bez dalšího profilování nelze změnu mimo párový FTRAN přiřadit
konkrétní operaci ani určit, jakou část způsobil rozptyl prostředí.

## Provedení a numerická kontrola

- Základem byl aktuální prototyp `0058de7b`. [Ověření auditů](results/ref.log)
  a [ověření předchozího experimentu](results/ref-screen.log) proběhla před
  měřením. Soubor [kernel.jl](kernel.jl) se bitově shoduje s předchozím
  experimentem. Použita byla výhradně varianta 5, jednoduché SIMD se
  společným zápisem. Zrychlená cesta nemění zacházení se zápornou nulou.
- Julia 1.13.0 na ARM64, čtyři samostatné procesy postupně na CPU 2,
  jedno vlákno Julie i BLAS. Vždy totožný vstup, steepest edge, FT/240
  s refaktorizací při první výstraze BTRANu. Primární i duální tolerance
  1e−7, tolerance nuly 1e−12. Obě časované reference byly nové.
- [Měřicí kód](worker.jl) časuje celé tělo aktivního
  `PackedPair.kernel!` od vstupu po závěrečné uložení stavu před návratem.
  Vnořený interval začíná před výběrem cesty permutace a končí po uložení
  spike. Obsahuje i kontroly a počty pro U, u kandidáta rovněž ověření
  inverzní mapy. Příprava slotu a závěrečné kontroly před zveřejněním
  spike jsou v čase párového FTRANu. V měření se žádný stav nepřehrával.
- [Zkrácený test](results/prefix.toml) porovnal při všech 960 voláních
  před U bitové vzory obou hodnot, spike, příznaky bezpečnosti a počty
  nenulových položek s nezávislou skalární kontrolou. Tato práce navíc
  byla v úplných bězích vypnuta. Cílené testy prošly v
  [běžném](results/fixtures-0.log) i [auditním](results/fixtures-1.log)
  režimu, včetně chybných indexů, duplicit, nečíselných hodnot a znamének nul.
- Všechny čtyři běhy dosáhly OPTIMAL, 172 925 iterací, 744 refaktorizací
  a 172 891 párových FTRANů. Shodovalo se všech 2 883 uložených kontrolních
  bodů, nastavení, stav monitoru bez časů, adaptivní přepínač, otisk
  primárního řešení a bity cíle (22 389 455,645278454). Vždy prošla
  primární přípustnost i závěrečná certifikace původní úlohy.
- Kandidát použil sloučenou cestu při všech 345 782 párových voláních
  obou úplných běhů dohromady. Vstupní podmínky, indexové kontroly,
  původní smyčka i dodatečné uložení spike při nesouladu s inverzní
  mapou zůstaly zachované.
- Kandidát odstraňuje druhý průchod přes 343 462 řádků za cenu čtení
  existující inverzní mapy při zápisu. Nenašel jsem nový nadbytečný
  průchod ani pomocné pole. Zahřátá smyčka v cílených testech alokovala
  0 B. Celkový kumulativní objem alokací se ve čtyřech bězích pohyboval
  v rozmezí 342,6538 až 342,6553 GB. Časovače používají dvě malá pole
  pro součty po oknech.

[Časy a rozdíly včetně oken](results/summary.json) ·
[Pořadí a výsledky běhů](results/launch.log) · [Časovače](timing.jl)

Z kořene pracovní kopie na commitu `0058de7b` lze ověřit otisky,
vstupy, nastavení, záznamy i souhrn bez dalšího řešení modelu.

```sh
python3 -B diagnostics/ft-paired-permutation-full/verify.py
```
