# Souvislé úseky v párovém FTRANu na dalších úlohách při FT/240

Měřeno proti přímému FT `0e1dec2c` na jádře 2 ARM64. Každý ze 16 běhů měl
samostatný proces s jedním vláknem Julie a jedním vláknem BLAS.
Po zahřátí následovalo celé řešení. Stejně jako u `medium.mps` se
použil duální simplex se steepest edge, presolve, automatickým škálováním
a refaktorizací při první výstraze monitoru BTRANu. Úlohy MIPLib se
řešily jako spojité relaxace. Primární i duální tolerance byla 10⁻⁷
a nulová tolerance 10⁻¹².

V prvním páru běžela reference před kandidátem, ve druhém za ním.
Tabulka v obou případech uvádí časy v pořadí reference → kandidát.
Kandidát používá přímé indexování v úsecích nejméně osmi položek
se souvislými fyzickými i výstupními indexy. Kratší úseky procházejí
původní smyčkou. Reference žádnou evidenci úseků nepotřebuje.

| Model | Pár | Dělení s výstupem (s) | Údržba úseků (s) | Celá párová fáze U včetně údržby (s) | Celé řešení (s) |
|---|---:|---:|---:|---:|---:|
| runtime | 1 | 0,02314 → 0,02025 (−12,49 %) | 0,00082 | 4,3708 → 3,8024 (−13,00 %) | 85,128 → 84,524 (−0,71 %) |
| runtime | 2 | 0,02320 → 0,01977 (−14,80 %) | 0,00084 | 4,2398 → 3,8849 (−8,37 %) | 85,038 → 83,164 (−2,20 %) |
| net12 | 1 | 0,14402 → 0,12244 (−14,98 %) | 0,00616 | 0,3237 → 0,3112 (−3,88 %) | 4,133 → 4,195 (+1,52 %) |
| net12 | 2 | 0,13950 → 0,12217 (−12,42 %) | 0,00554 | 0,3189 → 0,3119 (−2,18 %) | 4,139 → 4,116 (−0,55 %) |
| bab5 | 1 | 0,00702 → 0,00595 (−15,30 %) | 0,00038 | 0,6179 → 0,6350 (+2,77 %) | 9,862 → 10,068 (+2,08 %) |
| bab5 | 2 | 0,00709 → 0,00553 (−21,95 %) | 0,00033 | 0,6111 → 0,6311 (+3,28 %) | 9,726 → 10,057 (+3,41 %) |
| air04 | 1 | 0,00134 → 0,00182 (+35,56 %) | 0,00137 | 0,0971 → 0,1011 (+4,18 %) | 1,743 → 1,801 (+3,33 %) |
| air04 | 2 | 0,00141 → 0,00196 (+38,74 %) | 0,00140 | 0,1013 → 0,1016 (+0,34 %) | 1,834 → 1,782 (−2,85 %) |

Dělení s výstupem zahrnuje odloženou část ověřených jednopoložkových
sloupců U. Údržba zahrnuje potvrzení rotace i přípravu evidence před
výpočtem. Celá párová fáze U zahrnuje oba tyto časy, sestupnou
substituci i zbývající výstup. Přímou úsporu počítám jako čas dělení
s výstupem u reference po odečtení času stejné části kandidáta a jeho
údržby. Záporná hodnota znamená prodloužení.

| Model | Iterace | Refaktorizace | Párová volání | Podíl návštěv s odloženým dělením | Přímá úspora v obou párech (ms) | Maximální kapacita evidence (KiB) | Body trajektorie |
|---|---:|---:|---:|---:|---:|---:|---:|
| runtime | 30 440 | 131 | 17 216 | 2,98 % | +2,07 / +2,60 | 153,1 | 508 |
| net12 | 5 287 | 22 | 5 287 | 92,22 % | +15,42 / +11,78 | 153,1 | 89 |
| bab5 | 17 062 | 72 | 17 062 | 4,49 % | +0,70 / +1,22 | 32,1 | 285 |
| air04 | 4 493 | 19 | 4 487 | 14,34 % | −1,85 / −1,95 | 72,1 | 76 |

## Vyhodnocení

Největší přímou úsporu vykazuje `net12`. Všech 5 287 párových volání
využilo odložené dělení. Po započtení údržby činila úspora 0,37 %
a 0,28 % času celého referenčního běhu. Na `runtime` a `bab5` byla
pod 0,02 % v obou párech. Naměřené rozdíly v sekundách u celého řešení
tak na těchto dvou úlohách nelze vysvětlit samotným dělením s výstupem.

Na `air04` připadá na jedno volání s odloženým dělením v průměru
jen 230 sloupců oproti 12 930 na `net12`. Navíc bylo nutné provést
135 úplných sestavení. Už samotné dělení s výstupem se v obou párech
prodloužilo a údržba stála přibližně tolik jako původní dělení s výstupem.
Při tak krátkých časech má vliv i režie časovačů.

Dva páry na každé úloze nedokládají obecné zrychlení celého řešení.
Kandidát zůstává samostatným experimentem.

## Práce a paměť

Podíl odloženého dělení udává, na jakou část návštěv sloupců se může
optimalizace vztahovat. Zahrnuje i krátké úseky s původní smyčkou.
Příprava společného pole diagonál před ověřením způsobilosti je mimo
čas párové fáze U a zůstává v celkovém čase.

| Model | Pár | Volání s odloženým dělením | Úplná sestavení | Rotace | Rozdíl počtu alokací | Rozdíl alokovaných bajtů |
|---|---:|---:|---:|---:|---:|---:|
| runtime | 1 | 550 | 3 | 547 | +13 | +170 576 |
| runtime | 2 | 550 | 3 | 547 | +17 | +186 288 |
| net12 | 1 | 5 287 | 24 | 5 263 | +148 | +230 272 |
| net12 | 2 | 5 287 | 24 | 5 263 | +64 | +230 336 |
| bab5 | 1 | 730 | 5 | 725 | +66 | +39 304 |
| bab5 | 2 | 730 | 5 | 725 | +25 | +26 536 |
| air04 | 1 | 2 173 | 135 | 2 038 | +409 | +113 312 |
| air04 | 2 | 2 173 | 135 | 2 038 | +409 | +115 888 |

Rozdíly alokací jsou za celé řešení ve směru kandidát minus reference.
Zahřátí mimo měřený čas trvalo 17,952–28,933 s. Zbývající čas
kompilace v měřených bězích činil 0,010–0,012 s.

Kandidát přidává jedno pole úseků, každý po třech indexech. Při úplném
sestavení jednou projde obě permutace. Při potvrzené rotaci vyhledá
dotčený úsek a může posunout část pole. Práce při rotaci tak v nejhorším
případě roste lineárně s počtem úseků. V dlouhých úsecích odpadají dvě
nepřímá čtení indexů na sloupec. Nenašel jsem další řešení s bází ani
kopie čtyř výstupních a pracovních vektorů navíc v měřeném výpočtu.

## Ověření a reprodukce

Pro každou úlohu se všechny čtyři běhy porovnaly s první referencí.
Kontroly zahrnují vstup, nastavení, původní certifikaci, stav `OPTIMAL`,
primární přípustnost, bity cíle, otisk primárního řešení, iterace,
refaktorizace, kontroly monitoru, počty volání a návštěv sloupců i
bajtovou shodu vzorkované trajektorie. Ověření používá stejný výpočetní kód
a stejné záložní cesty jako [měření na medium.mps](../ft-paired-upper-contiguous-full/README.md).

Před měřením proběhl zkušební běh `runtime.mps` přes běžný vstup bez
požadovaného monitoru. Všechny výsledky v tabulkách pocházejí z nových
běhů s monitorem. Příkaz používá argument `medium` pro volbu vstupu
s trasováním. Model určuje cesta `FT_MODEL_PATH` v záznamu každého
spuštění a kontroluje se otisk načteného souboru.

Při prvním načtení `net12` se automatická volba formátu MPS zastavila
před řešením. Obě varianty všech tří úloh MIPLib používají stejný
[adaptér volného formátu](free-worker.jl). Pro `runtime.mps` se ověřuje
otisk [původního spouštěcího skriptu](runtime-run.py).

[Souhrn a otisky](results/summary.json) · [Měřicí skript](run.py)

Ověření uložených protokolů z kořene experimentální pracovní kopie

```sh
python3 -B diagnostics/ft-paired-upper-contiguous-models/run.py verify
```
