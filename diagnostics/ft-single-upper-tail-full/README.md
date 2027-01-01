# span16x4 v samostatném FTRANu na celém medium.mps při FT/240

V obou obrácených párech zlevnila U s výstupem i celý samostatný FTRAN.
Průměrně jde o 10,78 s (9,32 %) a 12,79 s (5,98 %). Doporučuji span16x4
k integraci pro přínos v těchto operacích. Rozdíl celého řešení změnil
mezi páry znaménko. Prototyp zůstal na aff360cd.

## Jednotlivé běhy

Časy v sekundách po zahřátí v pořadí měření. Čas U s výstupem je součástí
samostatného FTRANu a ten je součástí celého řešení.

| Pár | Běh | U s výstupem | Samostatný FTRAN | Celé řešení | Mimo samostatný FTRAN |
|---|---|---:|---:|---:|---:|
| 1 | [Prototyp](results/ref-1.toml) | 115,06 | 214,74 | 3 614,07 | 3 399,33 |
| 1 | [span16x4](results/span16x4-1.toml) | 103,34 | 198,51 | 3 572,44 | 3 373,93 |
| 2 | [span16x4](results/span16x4-2.toml) | 106,36 | 203,37 | 3 624,07 | 3 420,70 |
| 2 | [Prototyp](results/ref-2.toml) | 116,19 | 212,72 | 3 609,99 | 3 397,28 |

Rozdíly jsou čas span16x4 minus čas prototypu. Záporná hodnota znamená
úsporu. Výpočty vycházejí z nezaokrouhlených časů.

| Operace | Prototyp | span16x4 | Rozdíl 1 | Rozdíl 2 | Průměrný rozdíl | Změna |
|---|---:|---:|---:|---:|---:|---:|
| U s výstupem | 115,63 | 104,85 | −11,72 | −9,84 | −10,78 | −9,32 % |
| Samostatný FTRAN | 213,73 | 200,94 | −16,23 | −9,34 | −12,79 | −5,98 % |
| Celé řešení | 3 612,03 | 3 598,26 | −41,63 | +14,08 | −13,78 | −0,38 % |
| Mimo samostatný FTRAN | 3 398,30 | 3 397,31 | −25,40 | +23,42 | −0,99 | −0,03 % |

Na volání klesla U s výstupem z 2 562,03 na 2 323,22 µs a samostatný
FTRAN ze 4 735,75 na 4 452,45 µs. Ve druhém páru převážilo prodloužení
času mimo FTRAN o 23,42 s jeho úsporu 9,34 s. Dvě dvojice nestačí
k rozlišení vlivu kandidáta na okolní operace od rozptylu měření.

## Kde vznikla úspora

Na každé řešení připadlo 45 131 samostatných volání. Z toho v 38 853
případech bylo možné použít ověřený začátek U, celkem pro 10 831 604 675
sloupců. V obou bězích kandidát využil existující úseky 38 852krát.
Jednou použil původní indexování začátku U. Dalších 6 278 volání přešlo
na záložní cestu. Pozdní návrat při neplatné diagonále nenastal.

| Volání | Operace | Prototyp | span16x4 | Rozdíl 1 | Rozdíl 2 | Průměrný rozdíl |
|---|---|---:|---:|---:|---:|---:|
| Vhodná | U s výstupem | 74,42 | 62,85 | −11,69 | −11,46 | −11,57 |
| Vhodná | Samostatný FTRAN | 113,80 | 102,09 | −12,14 | −11,27 | −11,71 |
| Záložní cesta | U s výstupem | 41,21 | 42,00 | −0,03 | +1,62 | +0,79 |
| Záložní cesta | Samostatný FTRAN | 99,93 | 98,85 | −4,09 | +1,93 | −1,08 |

U vhodných volání klesla U s výstupem o 15,55 % a samostatný FTRAN
o 10,29 %. V [přehrávání na stejných stavech](../ft-single-upper-tail-screen/README.md)
šlo o 15,09 % a 9,05 %. Výsledky záložní cesty se mezi páry liší.

## Postup, kontroly a paměť

- [Spouštěcí skript](run.py) ověřuje zdroje, vstup, nastavení i podklady
  k původním výsledkům. Obě časované reference byly nové. Po zkoušce
  na 960 iteracích následovaly čtyři samostatné procesy bez překryvu na
  jádře 2. Julia 1.13.0 ARM64, jedno vlákno Julie i BLAS, dual steepest
  edge, presolve, automatické škálování, FT/240 s refaktorizací při první
  výstraze BTRANu. Monitor žádný zásah nevyvolal. Primární i duální
  tolerance 10⁻⁷, nulová 10⁻¹².
- [Časování](timing.jl) začíná u U po přípravě seznamu sloupců, před
  kontrolou dostupnosti diagonál. Končí po výstupní permutaci. Samostatný
  FTRAN obsahuje i přípravu seznamu, pokud ji dané volání vyvolalo.
  Do času řešení se nezapočítává zahřátí 26,78 až 28,39 s. Kompilace
  během řešení zabrala pod 0,03 s. Čas řešení zahrnuje GC 152,57 až
  158,41 s. Při načítání byly hlášeny výstrahy OpenSpecFun_jll a Bzip2_jll.
- [Jádro kandidáta](../ft-single-upper-tail-screen/kernel.jl) je původní
  varianta 8. Přednačítá o 16 pozic, seskupuje načtení koeficientů po
  čtveřicích a využívá připravené souvislé úseky párového FTRANu.
  Pořadí operací, kontroly diagonál, vlastnictví a stáří i původní
  záložní cesty zůstaly zachovány. Označení candidate v logu značí
  společný prototyp přímého FT. Volbu span16x4 určuje FT_SINGLE_SPAN16X4
  a potvrzuje ji single_timed.candidate v každém TOML.
- Všechny čtyři běhy skončily jako OPTIMAL po 172 925 iteracích a 744
  refaktorizacích. S certifikovaným během prototypu souhlasí otisky
  pivotů, bity cíle, primární řešení, závěrečná certifikace, monitor
  a všech 2 883 kontrolních bodů. Žádné selhání režimu ani přepnutí
  výpočetního backendu.
- Kontrola kódu nezjistila zbytečný další průchod přes vektor, kopie,
  další řešení s bází ani nové trvale držené pole. Při vhodných voláních
  přibývají přednačtení a čtení existujících popisů úseků, údržba při
  aktualizaci FT se nemění. Alokovaný objem během celého řešení se
  v průměru lišil o méně než 0,1 MB z 342,66 GB. Předchozí cílený test
  po zahřátí naměřil 0 B na volání u obou jader.

[Časy běhů](results/times.csv) · [Páry a rozklad](results/summary.json)

Ověření z kořene experimentální pracovní kopie na aff360cd

```sh
python3 -B diagnostics/ft-single-upper-tail-full/summary.py
(cd diagnostics/ft-single-upper-tail-full && sha256sum -c SHA256SUMS)
```
