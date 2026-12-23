# Fixed při permutaci mezi L a U na celém medium.mps při FT/240

Varianta `fixed` ušetřila při permutaci včetně zápisu spike v průměru
10,88 s. V párovém FTRANu jako celku zůstala úspora 3,56 s.
Celé řešení trvalo o 14,38 s a 2,90 s déle. Výsledky nepodporují
integraci kvůli zrychlení celého řešení. Dva páry nestačí k určení
příčiny malého rozdílu celkových časů.

## Běhy v pořadí měření

Časy jsou v sekundách. Permutace včetně uložení spike je součástí
párového FTRANu. Celé řešení obsahuje i čas GC, zahřátí je samostatné.

| Pár | Varianta | Permutace se spike | Párový FTRAN | Mimo párový FTRAN | Řešení | GC | Zahřátí |
|---|---|---:|---:|---:|---:|---:|---:|
| 1 | [Prototyp fused](results/medium-reference-1.toml) | 75,34 | 553,79 | 3 124,41 | 3 678,21 | 140,86 | 28,52 |
| 1 | [fixed](results/medium-fixed-1.toml) | 64,57 | 547,92 | 3 144,66 | 3 692,58 | 144,80 | 26,94 |
| 2 | [fixed](results/medium-fixed-2.toml) | 64,60 | 556,31 | 3 131,05 | 3 687,36 | 144,96 | 25,93 |
| 2 | [Prototyp fused](results/medium-reference-2.toml) | 75,60 | 557,55 | 3 126,91 | 3 684,46 | 143,47 | 26,79 |

Změny jsou vypočtené z nezaokrouhlených údajů jako fixed minus prototyp.
Procenta se vztahují k průměru obou referencí.

| Část | Změna v 1. páru | Změna ve 2. páru | Průměr prototypu | Průměr fixed | Rozdíl | Změna |
|---|---:|---:|---:|---:|---:|---:|
| Permutace se spike | −10,76 | −10,99 | 75,47 | 64,59 | −10,88 | −14,42 % |
| Zbytek párového FTRANu | +4,89 | +9,75 | 480,21 | 487,53 | +7,32 | +1,52 % |
| Párový FTRAN celkem | −5,87 | −1,24 | 555,67 | 552,12 | −3,56 | −0,64 % |
| Mimo párový FTRAN | +20,25 | +4,14 | 3 125,66 | 3 137,86 | +12,19 | +0,39 % |
| Řešení celkem | +14,38 | +2,90 | 3 681,33 | 3 689,97 | +8,64 | +0,23 % |

Na jedno volání klesla průměrná cena permutace se spike ze 436,51
na 373,58 µs a párového FTRANu z 3 214,01 na 3 193,43 µs.

## Kam se poděla úspora

V každém páru je osm odpovídajících úseků, sedm po 24 000 párových
voláních a poslední se 4 891 voláními. Všech 16 porovnání ukázalo
levnější permutaci (o 12,10 až 18,34 %) a zároveň dražší zbytek
párového FTRANu. Nejmenší zvýšení bylo jen 0,007 s. Zbytek je rozdíl
dvou časovačů a zahrnuje i fáze před permutací. Z tohoto měření nelze
zdražení přiřadit konkrétní substituci. Změnu času mimo párový FTRAN
se zde rovněž nepodařilo přiřadit konkrétní fázi.

Při stejných počtech volání, iterací i refaktorizací nelze rozdíl
vysvětlit větším počtem pivotů. Čas GC se zvýšil o 3,95 a 1,49 s
za celé řešení. Překrývá se s měřenými částmi. Celkové kumulativní
alokace se ve čtyřech bězích pohybovaly mezi 342,654 a 342,656 GB.

## Co se měřilo a ověřovalo

- Základem byl aktuální prototyp `270c3579`. Před měřením prošlo
  [ověření uložených auditů](results/ref.log) i [kontrola předchozího
  experimentu](results/ref-screen.log). Obě časované reference byly nové.
- Julia 1.13.0 na ARM64, čtyři samostatné procesy postupně na CPU 2,
  jedno vlákno Julie i BLAS. Vždy totožný vstup, steepest edge, FT/240
  s refaktorizací při první výstraze monitoru BTRANu. Původní primární
  a duální tolerance 1e−7 i tolerance nuly 1e−12 zůstaly zachované.
- [Kód kandidáta](kernel.jl) se bitově shoduje s předchozím měřením
  na stejných stavech. Použila se varianta 3, která načte adresy šesti
  polí před smyčkou uvnitř GC.@preserve. Všechny podmínky způsobilosti
  zůstávají v prototypu. Oba nepřímé indexy, inverzní mapa, příznaky
  konečnosti, znaménka nul, počty a původní záložní cesty zůstaly
  zachované. Příprava před L se nemění. Kontrola kódu nezjistila
  nový průchod vektorem, kopii, další řešení s bází ani nové uložené pole.
  Zahřátá smyčka v cílených testech alokovala 0 B.
- [Časování](worker.jl) začíná na vstupu do aktivního těla
  PackedPair.kernel! a končí po uložení výsledného stavu před návratem.
  Vnořený interval zahrnuje výběr cesty, celou permutaci, kontroly
  a uložení spike včetně případné zálohy. Závěrečné ověření před
  zveřejněním spike je v čase párového FTRANu. Bez přehrávání stavů.
- Cílené testy prošly v [běžném](results/fixtures-0.log)
  i [auditním](results/fixtures-1.log) režimu. V [kontrolním běhu](results/prefix.toml)
  do 960 iterací se při každém volání porovnaly obě složky před U
  a spike bitově se skalárním výpočtem, včetně příznaků a počtů.
  Tato práce navíc byla v úplných bězích vypnuta.
- Všechny čtyři běhy dosáhly OPTIMAL, 172 925 iterací, 744 refaktorizací
  a 172 891 párových FTRANů. Souhlasí všech 2 883 kontrolních bodů
  každého běhu, stav monitoru bez časů, otisk primárního řešení, bity
  cíle (22 389 455,645278454) a závěrečná certifikace původní úlohy.
  Sloučený zápis se použil ve všech voláních obou variant, fixed
  ve všech 345 782 párových voláních obou kandidátů dohromady.

[Souhrn včetně oken](results/summary.json) · [Pořadí běhů](results/launch.log) ·
[Časovače](timing.jl) · [Nezávislá kontrola rozdílů](verify.py)

Z kořene pracovní kopie na commitu `270c3579` lze ověřit otisky,
vstupy, nastavení, uložené výsledky a přepočet časů bez dalšího řešení.

```sh
python3 -B diagnostics/ft-paired-permutation-fixed-full/verify.py
```
