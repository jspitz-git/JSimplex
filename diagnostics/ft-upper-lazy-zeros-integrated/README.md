# Odložené doplnění znaménkových nul v přímém FT

V řídkém jednotkovém BTRANu Float64 se před substitucí Uᵀ
inicializují jen dosažené řádky. Hodnotu nedosaženého řádku
dodá stávající pole znamének diagonál. Stejná hodnota se
použije při čtení koeficientů i při společném zápisu do řádku
pro FT a vektoru permutovaného pro historii.

Větev potřebuje ověřený řídký dosah, platný seznam U a původní
podmínky pro společné zachycení a permutaci. Při nevhodné
cache, širším dosahu nebo nekonečném či NaN mezivýsledku Uᵀ se použije
původní postup s úplným vektorem. Pokud náhradní průchod
vyžádá až přehrání historie nebo selže synchronizace řádků,
nejprve se doplní všechny zbývající znaménkové nuly. Původní
pořadí aritmetiky, kontroly a tolerance 10⁻⁷ pro primární
a duální přípustnost a 10⁻¹² pro nulu se zachovávají.

Každé způsobilé volání BTRANu mění plný zápis nul za
inicializaci dosažených řádků. Čtení ve stávající substituci
a kopii se doplní o test dosažitelnosti. Běžný průchod
využívá stávající značky, pole znamének a pracovní vektory.
Nepřidává nový průchod přes faktor, řešení s bází ani
trvalý buffer. Při náhradním výpočtu se celý vektor doplní před
předáním do původní cesty. V režimu `audit` se doplní i před
původním porovnáním pracovních vektorů s nativním BTRANem.
Volba `FT_LAZY_LIVE_STATS=1` zapne čítače použití a dosažených řádků.

## Ověření

| Úloha a režim | Iterace | Refaktorizace | Použití odložených nul |
|---|---:|---:|---:|
| afiro, FT/240, audit | 9 | 1 | 0 |
| sc50a, FT/240, audit | 33 | 1 | 0 |
| runtime.mps, FT/240, audit | 30 440 | 131 | 19 615 |
| runtime.mps, FT/640, audit | 31 945 | 53 | 20 320 |
| runtime.mps, FT/640, pasivní monitor | 31 945 | 53 | 20 320 |
| runtime.mps, FT/640, refaktorizace při první výstraze | 31 565 | 53 | 19 946 |
| runtime.mps, FT/640, vstup se záznamem trajektorie | 31 565 | 53 | 19 946 |

Všech sedm běhů prošlo původní certifikací.

Porovnání definic ověřilo, že integrovaná větev generuje stejné
výpočetní kroky jako měřený kandidát. Kontroly s hodnotami NaN
v pracovním vektoru pokryly znaménka nul v rychlé větvi,
původní substituci při širokém dosahu, neověřeném seznamu a
přetečení, i doplnění před záložním průchodem historie a při
chybě synchronizace. Pro celé `medium.mps` se přebírá certifikace
shodné měřené větve při FT/240 se zásahem. Všechny čtyři běhy
zopakovaly 172 925 iterací, 744 refaktorizací, cíl, otisk
primárního řešení a 2 883 kontrolních bodů.
[Ověření vstupů a certifikace](results/integration-verification.json)

Při měření celé úlohy `medium.mps` klesl čas v obrácených
párech o 1,95 % a 2,29 %. Počty alokací se lišily nejvýše
o dvě a kumulativní alokace o méně než 0,35 MB z přibližně
349,6 GB. Na `runtime.mps` při FT/640 se časy změnily
o +2,17 % a +0,02 %. Tyto časy pocházejí z experimentu
před integrací. [medium.mps](../ft-upper-lazy-zeros-full/results/summary.json)
· [runtime.mps](../ft-upper-lazy-zeros-full/results/runtime-summary.json)

## Reprodukce

```sh
python3 diagnostics/ft-upper-lazy-zeros-integrated/reproduce/audit.py
julia --startup-file=no diagnostics/ft-upper-lazy-zeros-integrated/reproduce/compare-live.jl
python3 diagnostics/ft-upper-lazy-zeros-integrated/verify-entrypoints.py
python3 diagnostics/ft-upper-lazy-zeros-integrated/verify-entrypoints.py verify
```
