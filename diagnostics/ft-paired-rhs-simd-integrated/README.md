# SIMD a společná kontrola indexu v párovém FTRANu

[Integrovaná příprava](reproduce/simd.jl) vyhodnocuje na ARM64 po
škálování obě hodnoty Float64 současně. Oba pruhy SIMD mají vlastní
počítadlo nul a příznak, zda se vyskytla nekonečná hodnota, NaN nebo
záporná nula. Počet nenulových položek v každé složce se získá
odečtením počtu obou druhů nul od délky vstupu.

Posun bitů doleva o jedno místo odstraňuje znaménko. Porovnání
s posunutým prahem nekonečna vyloučí i NaN. Zápornou nulu rozpoznává
původní bitový vzor. Škálování, zápis dvojice do existujícího bufferu
a pořadí řádků zůstaly stejné.

## Rozměry a záložní cesty

Před smyčkou se ověří typy a shoda délek obou vstupů, škály,
permutace a výstupu. Přístup do permutace je kontrolovaný. Její
hodnotu ověří `checkbounds` vůči škále. Všechny tři čtené vektory
jsou běžné vektory se stejnou množinou platných indexů, proto tato
kontrola postačuje i pro obě pravé strany. Kontrola proběhne před čtením.

[Zapojení](reproduce/loader.jl) mění jediné volání uvnitř již existující
větve pro proložená data. Na jiných architekturách, při dělení nebo
nesplnění nových podmínek pokračuje [předchozí příprava](../ft-paired-rhs-integrated/reproduce/rhs.jl).
Audit adaptivního FTRANu a ostatní režimy si zachovávají původní
smyčku. Kontroly aliasů, rozměrů, aritmetického prostředí, platnosti
faktoru i původní záložní řešení zůstaly beze změny. Tolerance primární
a duální přípustnosti zůstaly 10⁻⁷ a nulová tolerance 10⁻¹².

Položka `paired_rhs_simd` v protokolu potvrzuje instalaci podpory.
Pouze ověřovací běh na začátku medium.mps počítá volání SIMD v poli
`paired_rhs_simd_checks`. Porovnání s původní skalární aritmetikou
nadále provádí kontrola z předchozího prototypu.

## Dopad na práci a paměť

[V obou párech před integrací](../ft-paired-rhs-simd-full/README.md)
na celém medium.mps při FT/240 se příprava zkrátila, průměrně ze
104,32 na 83,52 s (−19,94 %). Každý běh zahrnoval 172 891 párových
příprav po 343 462 řádcích. Celé řešení bylo v prvním páru o 16,54 s
pomalejší a ve druhém o 44,54 s rychlejší. Zrychlení celého řešení
nelze spolehlivě potvrdit.

Při kontrole jsem nenašel žádný zbytečný průchod, kopii, nové řešení
soustavy ani trvale držené pole. Při každém způsobilém volání přibude
ověření typů a délek před jediným průchodem. Při aktualizaci FT ani při
refaktorizaci nevzniká další práce. [Samostatné měření](cost.jl)
srovnává integrované jádro a předchozí prototyp na shodných řídkých
i hustých datech po zahřátí. Pro každou hustotu používá 64 párů
v každém pořadí, ověření dat probíhá mimo čas.

[Výsledky po zahřátí](results/cost.txt) pro 343 462 řádků na ARM64
uvádějí průměry obou pořadí při částečné permutaci. V každém měření
měly obě varianty nulové alokace. Jde o čas přípravy na syntetických
datech mimo řešič.

| Hustota každé strany | Dosavadní příprava | SIMD | Změna |
|---|---:|---:|---:|
| 0,1 % | 692,54 µs | 590,14 µs | −14,79 % |
| 100 % | 715,10 µs | 567,96 µs | −20,58 % |

## Ověření

[Porovnání definic](reproduce/compare-live.jl) ověřuje shodu
s měřenou větví `combined`, podmínky zapnutí a zachování záložní
cesty. [Cílené testy](reproduce/fixtures.jl) kontrolují také znaménka
nul, podnormální hodnoty, nekonečna, NaN, různé délky, neplatné
indexy, obě škálování a alokace. [Ověřovač měření](reproduce/measured.py)
kontroluje uložené běhy proti [archivované referenci](previous-prototype.json).
Z těchto běhů pochází certifikace celého medium.mps.

[Po integraci](results/integration-verification.json) se na prvních
2 400 pivotech medium.mps při FT/240 ověřilo všech 2 400 příprav
SIMD včetně bitů obou vektorů, příznaků i počtů. Prošlo rovněž
2 400 bitových kontrol po substituci L a 25 kontrol po U. Zbývající
běhy pokrývají afiro a sc50a, běžný režim a audit runtime.mps při
FT/240, audit při FT/640, oba režimy monitoru BTRANu a samostatný
vstup pro velké modely.

Příkazy z kořene pracovní kopie ověří uložené výsledky a zopakují
samostatné měření jádra.

```sh
python3 -B diagnostics/ft-paired-rhs-simd-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no -O1 -g0 diagnostics/ft-paired-rhs-simd-integrated/cost.jl
```
