# Existující pole diagonál U v samostatném FTRANu na celém medium.mps

Při FT/240 klesl čas substituce U v samostatném FTRANu o 42,28 %,
čas samostatného FTRANu o 26,37 % a čas celého řešení o 2,23 %.
Kandidát vyhrál ve všech třech ukazatelích v obou obrácených párech.
Doporučuji jej k integraci. Prototyp zůstal na commitu d8ad57f2.

## Čtyři úplné běhy

Časy v sekundách po zahřátí, v pořadí měření. Čas U je součástí
samostatného FTRANu a ten je součástí celého řešení.

| Pár | Běh | U | Samostatný FTRAN | Celé řešení | Mimo samostatný FTRAN |
|---|---|---:|---:|---:|---:|
| 1 | [Reference](results/ref-1.toml) | 177,69 | 292,83 | 3 669,27 | 3 376,43 |
| 1 | [Kandidát](results/cache-1.toml) | 105,48 | 221,20 | 3 617,79 | 3 396,58 |
| 2 | [Kandidát](results/cache-2.toml) | 103,94 | 216,74 | 3 558,62 | 3 341,88 |
| 2 | [Reference](results/ref-2.toml) | 185,16 | 301,96 | 3 670,89 | 3 368,93 |

Úspora je čas reference minus čas kandidáta. Procenta v posledním sloupci
jsou vztažena k průměru referencí. Výpočty používají nezaokrouhlené časy.

| Operace | Reference | Kandidát | Úspora v páru 1 | Úspora v páru 2 | Průměrná úspora | Podíl |
|---|---:|---:|---:|---:|---:|---:|
| Substituce U | 181,42 | 104,71 | 72,21 | 81,22 | 76,71 | 42,28 % |
| Samostatný FTRAN | 297,40 | 218,97 | 71,63 | 85,22 | 78,42 | 26,37 % |
| Celé řešení | 3 670,08 | 3 588,20 | 51,48 | 112,27 | 81,88 | 2,23 % |

Celé řešení zrychlilo o 1,40 % a 3,06 %. Mimo samostatný FTRAN se čas
v prvním páru zvýšil o 20,15 s a ve druhém klesl o 27,05 s. To vysvětluje
47,20 s z rozdílu 60,80 s mezi úsporami obou párů. Dva páry nestačí k určení
příčiny tohoto kolísání. Konzistentní přínos v samotné U potvrzuje také
[předchozí srovnání na shodných stavech](../ft-single-diagonal-replay/README.md)
s poklesem o 42,52 %. Při živém řešení se do samostatného FTRANu započítává
i případná příprava nebo obnova seznamů.

## Původ úspory

V každém běhu proběhlo 45 131 samostatných volání. Čas na volání klesl
u U z 4,020 na 2,320 ms a u samostatného FTRANu z 6,590 na 4,852 ms.

| Rozměr | Volání | Použití pole v každém běhu kandidáta | Průměr U v s, reference → kandidát | Průměr FTRANu v s, reference → kandidát |
|---|---:|---:|---:|---:|
| Po presolve, 343 462 řádků | 39 671 | 38 853 | 145,88 → 69,90 | 209,77 → 133,15 |
| Původní, 586 972 řádků | 5 460 | 0 | 35,54 → 34,81 | 87,62 → 85,82 |

V obou bězích kandidát využil pole v 86,09 % volání a původní smyčku
v dalších 6 278 voláních. Součet délek ověřených začátků U byl v obou
případech 10 831 604 675 sloupců. Po presolve se ušetřilo 75,98 s ze
76,71 s v U. V původním rozměru nebyla rychlejší větev použita.

[Kandidát](../ft-single-diagonal-replay/kernel.jl) kontroluje vlastnictví,
platnost, stáří, pořadí, úplnost seznamu, rozměry, prostředí a překryv
paměti. Při nesplnění podmínek volá původní substituci. Koncové sloupce
včetně veškerého odčítání zachovávají původní smyčku a pořadí. V ověřeném
začátku jednopoložkových sloupců se pro dělení načte již uložená diagonála.
Při nulové či nekonečné hodnotě nebo NaN se dosud nezpracované sloupce
dopočítají původní smyčkou. Operace s výstupem a spike se nezměnily.

Nenašel jsem v kandidátovi dodatečný průchod vektorem, kopii, nové řešení
s bází ani nové trvalé pole. Používá pohledy a pole neobnovuje. V cíleném
předchozím měření alokovaly obě substituce U po zahřátí 0 B. Celé řešení
alokovalo u kandidáta průměrně o 22 alokací a 687 760 B více při celkovém
objemu přibližně 342,66 GB alokací na běh. Z těchto součtů nelze připsat
rozdíl konkrétní smyčce. Čas GC v řešení byl v průměru 154,50 s u reference
a 151,00 s u kandidáta.

## Metodika a správnost

- [Aktuální prototyp](../current-direct-ft.md) reuse8, Julia 1.13.0 ARM64,
  CPU 2, jedno vlákno Julie i BLAS, jednotlivé procesy bez souběhu.
  Float64, dual steepest edge, presolve, automatické škálování, FT/240
  s refaktorizací při první výstraze BTRANu. Primární a duální tolerance
  10⁻⁷, nulová tolerance 10⁻¹². Ověřeny otisky zdrojů, vstupu, nastavení,
  [uložených auditů](../ft-single-diagonal-replay/reference.log) a podkladů.
- [Měření](timing.jl) obaluje stejná místa obou variant. V U zahrnuje
  kontrolu použitelnosti a počítá vybranou délku bez opakované kontroly.
  Údaj candidate v běžném výpisu ovladače označuje společný prototyp FT.
  Volbu experimentální smyčky určuje FT_SINGLE_CACHE a dokládá ji
  single_timed.candidate ve výsledku. Párová cesta zůstala nedotčená.
  Každý proces se zahříval samostatně 25,98 až 28,72 s mimo čas řešení,
  kompilace uvnitř řešení trvala méně než 0,03 s. Čas řešení zahrnuje GC,
  diagnostiku a závěrečné kontroly.
- Po [kontrole na 960 iteracích](results/prefix.toml) doběhly všechny
  čtyři běhy do OPTIMAL po 172 925 iteracích a 744 refaktorizacích.
  S uloženou referencí souhlasí otisk pivotů včetně kroků, všech 2 883
  kontrolních bodů zaplnění U a primární nepřípustnosti, monitor mimo
  časování, bity cíle, otisk primárního řešení i závěrečná certifikace.
  Při načítání se ve všech procesech objevila varování o importech
  OpenSpecFun_jll a Bzip2_jll. Kontroly prošly bez selhání backendu.

[Tabulka CSV](results/times.csv) · [Souhrn včetně rozdílů kandidát minus reference](results/summary.json)
· [Spuštění](run.py) · [Přepočet](summary.py)

Ověření z kořene experimentální pracovní kopie na d8ad57f2

```sh
(cd diagnostics/ft-single-diagonal-full && sha256sum -c SHA256SUMS)
python3 -B diagnostics/ft-single-diagonal-full/summary.py
```
