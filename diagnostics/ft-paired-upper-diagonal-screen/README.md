# Párová substituce U na medium.mps při FT/240

Přímý FT `8f3466ec`, profilovaný úsek 12 000 pivotů z `medium.mps`, CPU 2,
jedno vlákno Julie a BLAS. V obou pravých stranách zůstaly původní hodnoty.
49 stavů bylo vzorkováno po 247 voláních. Pokryly 49 různých stáří
historie od 0 do 238 aktualizací. Počty jsme zjišťovali odděleně od časování.

| Práce v párové substituci U | Průměr na volání | Podíl navštívených sloupců |
|---|---:|---:|
| Navštívené aktivní sloupce se dvěma děleními | 343 462 | 100 % |
| Sloupce s pouhou diagonálou | 338 568 | 98,58 % |
| Diagonály přesně −1 | 292 834 | 85,26 % |
| Mimodiagonální koeficienty skutečně použité společným průchodem | 59 332 | |
| Aplikace mimodiagonálního koeficientu na jednu pravou stranu | 60 077 | |

Každý vzorek měl v adaptivní aritmetice povolené přeskakování nul u první
pravé strany a zakázané u druhé. Na 99,66 % navštívených sloupců se vybrala
větev pro jedinou pravou stranu. Skutečné použití koeficientu závisí i na tom,
zda sloupec mimodiagonální koeficienty obsahuje. Průchod U byl v uvedených
počtech vždy fyzicky kanonický a používal společnou mapu. Předchozí sonda
vzorkovala jen stáří 0 a 239. Výše uvedené výsledky vycházejí z nového
vzorkování uvnitř cyklů.

Zkoušená varianta na kanonické cestě používá jediné ověření, že poslední
fyzický index je diagonála se stejnou mapou. Stejnou informaci využije
pro čtení diagonály a délku mimodiagonálního průchodu. U sloupce pouze
s diagonálou vynechá větvení pro aktualizace. Pro nekanonický sloupec nebo
jinou mapu platí původní logické vyhledání diagonály a původní vynechání
její položky při aktualizaci. Dělení, pořadí aritmetiky a podmínky
přeskakování nul u skutečných aktualizací zůstaly původní.

| Pořadí měření | Reference (ms) | Kandidát (ms) | Změna | Rychlejší stavy |
|---|---:|---:|---:|---:|
| Reference → kandidát | 3,121 | 2,976 | −4,65 % | 41/49 |
| Kandidát → reference | 3,181 | 3,008 | −5,46 % | 43/49 |

Na každém stavu proběhlo šest opakování každého ramene v každém pořadí.
Vektor byl obnoven před každým opakováním mimo měřený úsek. Časy zahrnují
původní substituci nebo celý její kandidátní protějšek. Rozdíl měří společný
dopad odstranění duplicitní kontroly a prázdných průchodů. Samostatnou cenu
aritmetiky nad koeficienty tento pokus neurčuje. Měřené varianty měly nulové
alokace a kandidát neudržuje další pole.

Výstup kandidáta a diagnostického přehrání se bitově shodoval s referencí
na všech 49 stavech a 12 syntetických případech. Ty zahrnují obě volby
přeskakování nul v obou pravých stranách, znaménkové nuly, subnormální
hodnotu, nekonečno, prázdný sloupec a odlišnou mapu. S původním auditem se
shodlo všech 200 bodů trajektorie a 50 refaktorizací do pivotu 12 000.
Živý řešič stále volal původní substituci. Kandidátní jádro běželo pouze
na kopiích pravých stran, takže z časů nevyvozujeme úsporu za celý solve
ani za pozdější fáze.

[Souhrn](results/upper-screen.json) ·
[Surový report](results/smoke-forward.toml) ·
[Trajektorie](results/smoke-forward.toml.trajectory.tsv)

Pro nové měření spusťte z kořene pracovní kopie
`python3 -B diagnostics/ft-paired-upper-diagonal-screen/run.py smoke`
s `FT_FORWARD_PROFILE_RESULTS` nastaveným na nový výstupní adresář.
