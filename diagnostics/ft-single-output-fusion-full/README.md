# Sloučení dělení s výstupem v samostatném FTRANu na celém medium.mps

Při FT/240 sloučení zlevnilo U s výstupem v obou párech na voláních,
kde se použilo. Po zahrnutí záložní cesty se výsledek lišil podle páru.
Ani u celého řešení se úspora nepotvrdila v obou párech. Doporučuji
posuzovat kandidáta podle úspory v upravené smyčce a při rozhodování
o integraci nepočítat s celkovou úsporou 41 sekund.

## Dva obrácené páry

Časy v sekundách v pořadí měření. Čas U s výstupem je součástí
samostatného FTRANu a ten je součástí celého řešení.

| Pár | Běh | U s výstupem | Samostatný FTRAN | Celé řešení | Mimo samostatný FTRAN |
|---|---|---:|---:|---:|---:|
| 1 | [Reference](results/ref-1.toml) | 121,67 | 217,00 | 3 481,07 | 3 264,07 |
| 1 | [Sloučení](results/fuse-1.toml) | 123,49 | 228,01 | 3 505,66 | 3 277,66 |
| 2 | [Sloučení](results/fuse-2.toml) | 115,57 | 207,17 | 3 524,93 | 3 317,76 |
| 2 | [Reference](results/ref-2.toml) | 129,86 | 223,09 | 3 631,51 | 3 408,41 |

Rozdíly jsou čas kandidáta minus čas reference. Záporná hodnota znamená
úsporu. Procenta vycházejí z průměrných časů před zaokrouhlením.

| Operace | Reference | Kandidát | Rozdíl 1 | Rozdíl 2 | Průměrný rozdíl | Změna |
|---|---:|---:|---:|---:|---:|---:|
| U s výstupem | 125,77 | 119,53 | +1,82 | −14,29 | −6,23 | −4,96 % |
| Samostatný FTRAN | 220,05 | 217,59 | +11,00 | −15,93 | −2,46 | −1,12 % |
| Celé řešení | 3 556,29 | 3 515,29 | +24,59 | −106,58 | −41,00 | −1,15 % |
| Mimo samostatný FTRAN | 3 336,24 | 3 297,71 | +13,59 | −90,65 | −38,53 | −1,15 % |

Samostatný FTRAN trval v průměru 4 875,79 proti 4 821,20 µs na volání.
U s výstupem trvala 2 786,70 proti 2 648,56 µs. Časy celých referenčních
řešení se liší o 150,43 s. Z průměrné úspory celého řešení připadá
38,53 s na části mimo měřený FTRAN. Dva páry neumožňují tento rozdíl
spolehlivě připsat změně výstupu.

## Kde se úspora projevila

V každém běhu mělo 38 853 ze 45 131 volání (86,09 %) ověřený začátek
U s použitelným polem diagonál. Šlo vždy o 10 831 604 675 sloupců.
Zbylých 6 278 volání použilo záložní cestu. Časy v sekundách jsou součty
za řešení, zprůměrované přes dva běhy dané varianty.

| Volání | Operace | Reference | Kandidát | Rozdíl 1 | Rozdíl 2 | Průměrný rozdíl |
|---|---|---:|---:|---:|---:|---:|
| Vhodná pro sloučení | U s výstupem | 83,26 | 73,60 | −6,49 | −12,84 | −9,66 |
| Vhodná pro sloučení | FTRAN | 120,22 | 110,86 | −6,38 | −12,34 | −9,36 |
| Záložní cesta | U s výstupem | 42,50 | 45,93 | +8,31 | −1,45 | +3,43 |
| Záložní cesta | FTRAN | 99,83 | 106,72 | +17,38 | −3,59 | +6,90 |

V prvním páru se 17,33 s z rozdílu 17,38 s na záložní cestě objevilo
při 5 460 voláních s původním rozměrem 586 972 řádků. V tomto rozměru
se sloučení nepoužilo ani jednou. Ve druhém páru stejná fáze naopak
zlevnila o 2,28 s. U samotných dvou běhů kandidáta se čas této fáze
lišil o 18,29 s. Samotné časování neodliší vliv prostředí od vlivu
rozložení kódu či dat. U zmenšené úlohy (39 671 volání) FTRAN zlevnil
o 6,33 a 13,65 s. Směr úspory je v souladu s [přehráváním na stejných
stavech](../ft-single-output-fusion-replay/README.md).

## Podmínky a ověření

- Experiment vychází z čistého sledovaného stavu 7ee59806. Prototyp se
  nezměnil. Ověřeny otisky zdrojů, podkladů, medium.mps, nastavení i
  [předchozí doklady](../ft-single-output-fusion-replay/precheck.log).
  V obou párech proběhly nové časované reference. Před měřením prošla
  zkouška kandidáta na 960 iteracích se 34 použitími a 7 záložními průchody.
- Julia 1.13.0 na ARM64, čtyři samostatné procesy bez překryvu, vždy
  jádro 2 a jedno vlákno Julie i BLAS. Duální steepest edge, FT/240,
  refaktorizace při první výstraze BTRANu, presolve, automatické škálování,
  primární a duální tolerance 10⁻⁷ a nulová 10⁻¹². Monitor nevyvolal zásah.
  Zahřátí 26,12 až 28,95 s je mimo čas řešení, kompilace během řešení
  pod 0,03 s. Hodiny řešení zahrnují GC (147,29 až 180,77 s).
  Při importu se ve všech bězích objevila varování OpenSpecFun_jll a Bzip2_jll.
- [Časovač](timing.jl) začíná po přípravě seznamu U před kontrolou
  použitelnosti diagonál a končí po posledním výstupním zápisu. V obou
  variantách zaznamenává výsledek stávající kontroly bez druhého průchodu.
  Celý samostatný FTRAN zahrnuje i obnovu seznamu, pokud ji volání vyvolalo.
  [Kandidát](../ft-single-output-fusion-replay/kernel.jl) zachovává
  kontroly, pořadí dělení, zápis pracovního vektoru a původní záložní
  substituci včetně pokračování od neplatné diagonály.
- Všechny výsledky jsou OPTIMAL po 172 925 iteracích a 744 refaktorizacích.
  Shodují se otisky pivotů, cíl, primární řešení, závěrečná certifikace,
  monitor a všech 2 883 kontrolních bodů v každém běhu. Žádné selhání
  režimu ani přepnutí výpočetního backendu.
- Nenašel jsem zbytečnou novou práci nebo trvale drženou paměť. Přibyly
  konstantní kontroly překryvu a rozměrů, odpadl zvláštní průchod přes
  ověřené počáteční sloupce. Celkový objem alokací během řešení vzrostl
  v průměru o 762 024 B z 342,66 GB (0,00022 %). Předchozí cílené měření
  na zahřátém jádře ukázalo 0 B v obou variantách. Z rozdílu celých běhů
  nelze určit místo alokací.

[Časy jednotlivých běhů](results/times.csv) · [Páry a rozklad](results/summary.json)

Ověření z kořene experimentální pracovní kopie na 7ee59806

```sh
python3 -B diagnostics/ft-single-output-fusion-full/summary.py
(cd diagnostics/ft-single-output-fusion-full && sha256sum -c SHA256SUMS)
```
