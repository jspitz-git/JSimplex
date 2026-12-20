# Příprava pravých stran pomocí pěti ukazatelů v párovém FTRANu

[Integrovaná varianta fixed](reproduce/fixed.jl) načte před smyčkou adresy
permutace řádků, škálování, obou pravých stran a proloženého výstupu.
Ukazatele zůstávají uvnitř `GC.@preserve`. V průběhu smyčky se pole
nezvětšují ani nepředávají uživatelským funkcím. Ukazatele se mezi
voláními neuchovávají.

## Kontroly a záložní cesta

[Zapojení](reproduce/loader.jl) v běžném jádře mění jen jedno volání.
Původní kontroly rozměrů, aliasů, platnosti faktoru a aritmetického
prostředí zůstaly včetně záložní smyčky. Optimalizace vyžaduje ARM64,
škálování násobením a splnění [původních podmínek SIMD](../ft-paired-rhs-simd-integrated/reproduce/simd.jl).
Kontrola před smyčkou zaručuje běžné vektory stejných délek a správných
typů. Společný rozsah `eachindex(data,o)` pokrývá čtení permutace a zápis
výstupu. Každý načtený index musí před přístupem k trojici čísel projít
`checkbounds(sc,j)`. Škála i obě pravé strany mají stejný rozsah 1 až n.

Při dělení, mimo ARM64 nebo pro nevyhovující pole zůstává dosavadní
příprava. Nemění se pořadí aritmetických operací, vyhodnocení konečnosti,
záporných nul ani počtů nenulových hodnot. Tolerance primární a duální
přípustnosti zůstaly 10⁻⁷ a nulová tolerance 10⁻¹².

Položka `paired_rhs_fixed` potvrzuje instalovanou podporu. Pouze
kontrolní běh na začátku medium.mps počítá použití v poli
`paired_rhs_fixed_checks` a pro přímé porovnání zvlášť připraví oba
vektory původním SIMD jádrem. Nadále běží i nezávislá skalární kontrola.

## Dopad na práci a paměť

V běžném řešení jsem nenašel žádný zbytečný průchod, kopii, trvale držené
pole ani další řešení soustavy. Na každé způsobilé volání se jednou
načte pět adres. Jediný průchod zůstává lineární v počtu řádků.
Při aktualizaci FT ani při refaktorizaci nevzniká nová práce.
Dočasné pole pro přímé porovnání je vyhrazeno ověřovacímu běhu.

[Samostatné měření](cost.jl) na ARM64 po zahřátí zahrnuje 64 párů
v každém pořadí pro každou hustotu, 343 462 řádků a částečnou permutaci.
Časy jsou průměry obou pořadí, bitové kontroly probíhají mimo měření.
Obě jádra měla nulové alokace. [Výsledky](results/cost.txt) platí pro
syntetické vektory mimo řešič.

| Hustota každé strany | Dosavadní SIMD | fixed | Změna |
|---|---:|---:|---:|
| 0,1 % | 444,49 µs | 321,47 µs | −27,68 % |
| 100 % | 470,32 µs | 352,40 µs | −25,07 % |

Ve [dvou obrácených párech před integrací](../ft-paired-rhs-fixed-full/README.md)
na celém medium.mps při FT/240 klesla průměrná doba přípravy z 83,76
na 73,32 s (−12,46 %). Celé řešení bylo v prvním páru o 10,67 s
pomalejší a ve druhém o 1,01 s rychlejší. Zrychlení celého řešení
není prokázáno. Při opakování na 384 stejných stavech a pravých stranách
se zpomalení navazujících operací nepotvrdilo.

## Ověření

[Porovnání definic](reproduce/compare-live.jl) vybere z měřeného jádra
větev s ukazateli, ověří tělo smyčky, podmínky zapnutí a zachování
záložní cesty. [Cílené testy](reproduce/fixtures.jl) zahrnují i vektory
s posunutým začátkem v paměti, neplatné indexy v každé pozici, rozdílné
délky, obě škálování, znaménkové nuly, podnormální hodnoty, nekonečna,
NaN a alokace. [Kontrola měření](reproduce/measured.py) ověřuje oba
páry vůči [archivované referenci](previous-prototype.json). Z těchto
běhů pochází certifikace celého medium.mps.

[Po integraci](results/integration-verification.json) se na počátku
medium.mps při FT/240 ověřilo všech 2 400 párových příprav včetně obou
příznaků a počtů, 2 400 výsledků substituce L a 25 výsledků po U.
Další běhy zahrnují afiro, sc50a, běžný režim i audit runtime.mps
při FT/240, audit při FT/640, oba režimy monitoru BTRANu a vstup pro
velké modely.

Příkazy z kořene pracovní kopie ověří uložené podklady a zopakují
samostatné měření jádra.

```sh
python3 -B diagnostics/ft-paired-rhs-fixed-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no -O1 -g0 diagnostics/ft-paired-rhs-fixed-integrated/cost.jl
```
