# block4 v samostatném FTRANu na celém medium.mps při FT/240

**Doporučuji block4 k integraci.** Ve dvou obrácených párech ušetřil
na U s výstupem 5,16 a 5,21 s. Samostatný FTRAN i celé řešení byly
v obou párech rychlejší. Z průměrných 35,95 s úspory celého řešení
připadá 32,16 s na části mimo samostatný FTRAN. Z těchto dvou párů
nelze celou úsporu připsat změně v U. Prototyp zůstává na `4062e89d`.

## Úplné běhy v pořadí měření

Časy v sekundách po zahřátí. U s výstupem je součástí samostatného
FTRANu, který je zahrnutý v čase řešení.

| Pár | Běh | U s výstupem | Samostatný FTRAN | Celé řešení | Mimo samostatný FTRAN |
|---|---|---:|---:|---:|---:|
| 1 | [span16x4](results/ref-1.toml) | 105,44 | 204,24 | 3 599,09 | 3 394,85 |
| 1 | [block4](results/block4-1.toml) | 100,28 | 198,24 | 3 545,38 | 3 347,13 |
| 2 | [block4](results/block4-2.toml) | 99,88 | 196,79 | 3 540,01 | 3 343,22 |
| 2 | [span16x4](results/ref-2.toml) | 105,09 | 198,37 | 3 558,20 | 3 359,82 |

Rozdíly jsou čas block4 minus čas span16x4. Záporné hodnoty znamenají
úsporu. Všechny rozdíly jsou vypočteny z nezaokrouhlených časů.

| Operace | Průměr span16x4 | Průměr block4 | Rozdíl 1 | Rozdíl 2 | Průměrný rozdíl | Změna |
|---|---:|---:|---:|---:|---:|---:|
| U s výstupem | 105,27 | 100,08 | −5,16 | −5,21 | −5,19 | −4,93 % |
| Zbytek samostatného FTRANu | 96,04 | 97,44 | −0,84 | +3,63 | +1,40 | +1,45 % |
| Samostatný FTRAN | 201,31 | 197,52 | −6,00 | −1,59 | −3,79 | −1,88 % |
| Mimo samostatný FTRAN | 3 377,34 | 3 345,18 | −47,71 | −16,60 | −32,16 | −0,95 % |
| Celé řešení | 3 578,65 | 3 542,70 | −53,71 | −18,19 | −35,95 | −1,00 % |

Na jedno volání klesl čas U s výstupem z 2 332,50 na 2 217,53 µs
a samostatného FTRANu z 4 460,56 na 4 376,51 µs.

## Kde se změnil čas

V každém běhu nastalo 45 131 samostatných volání. Z toho bylo možné
38 853krát použít ověřený začátek U s celkem 10 831 604 675 sloupci.
Ve 38 852 případech byly k dispozici souvislé úseky a jednou zůstalo
původní indexování. Zbylých 6 278 volání prošlo záložní cestou.
Pozdní návrat při neplatné diagonále nenastal.

| Volání | Operace | span16x4 | block4 | Rozdíl 1 | Rozdíl 2 | Průměrná změna |
|---|---|---:|---:|---:|---:|---:|
| Vhodná | U s výstupem | 63,20 | 57,38 | −5,43 | −6,22 | −9,22 % |
| Vhodná | Samostatný FTRAN | 101,82 | 95,89 | −5,30 | −6,55 | −5,82 % |
| Záložní cesta | U s výstupem | 42,07 | 42,70 | +0,27 | +1,01 | +1,52 % |
| Záložní cesta | Samostatný FTRAN | 99,49 | 101,63 | −0,70 | +4,97 | +2,15 % |

Menší úsporu samostatného FTRANu ve druhém páru vysvětluje nárůst
času volání na záložní cestě o 4,97 s. Jejich výpočet zůstal shodný.
U vhodných volání odpovídá přínos [předchozímu měření na stejných
stavech](../ft-single-upper-block-screen/README.md), kde U s výstupem
zlevnila o 8,61 % a samostatný FTRAN o 4,93 %.

## Kontroly, nastavení a paměť

- [Spouštěcí skript](run.py) ověřil otisky zdrojů, podkladů, vstupu
  a nastavení. Uložený audit reference se použil znovu. Obě časované
  reference byly nové. Po 960 kontrolních iteracích kandidáta proběhly
  čtyři samostatné procesy bez překryvu na jádře 2. Julia 1.13.0 ARM64,
  jedno vlákno Julie i BLAS, dual steepest edge, presolve, automatické
  škálování, FT/240 s refaktorizací při první výstraze BTRANu. Monitor
  žádný zásah nevyvolal. Primární i duální tolerance 10⁻⁷, nulová 10⁻¹².
- [Časování](timing.jl) zahrnuje v U kontrolu dostupnosti diagonál,
  substituci i úplný výstup po permutaci. Přípravu seznamu sloupců
  zahrnuje až čas samostatného FTRANu. Zahřátí 26,17 až 27,02 s je mimo
  čas řešení. Kompilace během řešení zabrala pod 0,03 s. Čas řešení
  zahrnuje GC 148,78 až 162,11 s. Průměrný čas GC byl u block4 o 5,82 s
  kratší. Nelze jej přičíst k časovým rozdílům jako samostatnou úsporu.
  Při importu se objevila upozornění OpenSpecFun_jll a Bzip2_jll.
- [Jádro block4](../ft-single-upper-block-screen/kernel.jl) používá
  `Val(2)`. V souvislých úsecích od osmi položek ověřuje čtyři konečné
  nenulové diagonály před dělením. Při chybě převezme nezpracovanou
  čtveřici původní jednotlivá kontrola. Zůstává sestupné pořadí,
  kontrola vlastnictví, stáří a překryvů, přednačtení o 16 sloupců
  i původní záložní cesta. Označení candidate v logu je společné pro
  prototyp přímého FT. Volbu block4 určuje `FT_SINGLE_BLOCK4`
  a potvrzuje ji `single_timed.candidate` v každém TOML.
- Všechny čtyři běhy skončily jako OPTIMAL po 172 925 iteracích
  a 744 refaktorizacích. S certifikovanou referencí se shodují otisky
  pivotů, bity cíle, primární řešení, závěrečná certifikace,
  monitor i všech 2 883 kontrolních bodů. Žádné selhání režimu ani
  přepnutí výpočetního backendu.
- Kontrola kódu nezjistila zbytečný průchod vektorem, kopii, další
  řešení s bází ani nové trvale držené pole. Přibývá kontrola rozsahu
  na vhodný úsek. Při aktualizaci FT ani refaktorizaci nepřibývá práce.
  Průměrný alokovaný objem při řešení vzrostl o 0,33 MB z 342,66 GB.
  [Cílený test](../ft-single-upper-block-screen/results/cost.log)
  po zahřátí naměřil 0 B na volání u obou jader na řídkém i hustém vstupu.

[Časy běhů](results/times.csv) · [Páry a rozklad](results/summary.json)

Ověření z kořene experimentální pracovní kopie na commitu 4062e89d

```sh
python3 -B diagnostics/ft-single-upper-block-full/summary.py
(cd diagnostics/ft-single-upper-block-full && sha256sum -c SHA256SUMS)
```
