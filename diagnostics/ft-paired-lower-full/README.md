# Seznam aktivních sloupců L na celém medium.mps při FT/240

Párová substituce L včetně údržby seznamu se zkrátila v průměru
z 48,567 na 1,092 s (−97,75 %). S navazujícími operacemi byla úspora
44,40 a 46,22 s. Celé řešení bylo v prvním páru o 16,74 s pomalejší
a ve druhém o 103,02 s rychlejší. Průměrná úspora 43,14 s (1,15 %)
je orientační. Dva páry se v celkovém čase neshodly ani na směru změny.

## Dva obrácené páry

Měřeno postupně na jádře 2 ARM64, Julia 1.13.0, jedno vlákno Julie
a BLAS, Float64, duální metoda se steepest edge, FT/240 s refaktorizací
při první výstraze monitoru BTRANu. Obě reference jsou čerstvé běhy
prototypu `e410a282`. Každé řešení mělo vlastní proces. První pár
běžel v pořadí reference → seznam, druhý seznam → reference.
Zahřátí (25,76 až 26,15 s) je mimo čas řešení, kompilace během
každého celého řešení trvala méně než 0,013 s.

| Část | Pár | Reference (s) | Seznam (s) | Rozdíl (s) |
|---|---:|---:|---:|---:|
| L bez údržby seznamu | 1 | 48,309 | 0,891 | −47,419 |
| L bez údržby seznamu | 2 | 48,824 | 0,869 | −47,955 |
| Údržba seznamu | 1 | 0 | 0,208 | +0,208 |
| Údržba seznamu | 2 | 0 | 0,217 | +0,217 |
| L včetně údržby | 1 | 48,309 | 1,098 | −47,211 |
| L včetně údržby | 2 | 48,824 | 1,086 | −47,738 |
| Navazující operace | 1 | 127,425 | 130,236 | +2,811 |
| Navazující operace | 2 | 128,531 | 130,045 | +1,514 |
| L s údržbou a navazujícími operacemi | 1 | 175,735 | 131,335 | −44,400 |
| L s údržbou a navazujícími operacemi | 2 | 177,355 | 131,131 | −46,223 |
| Zbytek řešení | 1 | 3 524,802 | 3 585,947 | +61,144 |
| Zbytek řešení | 2 | 3 593,423 | 3 536,628 | −56,795 |
| **Celé řešení** | **1** | **3 700,537** | **3 717,281** | **+16,745** |
| **Celé řešení** | **2** | **3 770,778** | **3 667,760** | **−103,018** |

Rozdíly a procenta vycházejí z nezaokrouhlených časů. L se měří
po původní kontrole faktoru a volbě řídkosti obou pravých stran.
Čas bez údržby je rozdíl mezi celkovým časem L a vnořeným měřením
údržby. Navazující část obsahuje synchronizaci a přehrání historie,
permutaci do souřadnic U, zjištění hustoty a uložení spike. Končí
před získáním seznamu U. Zbytek je dopočtený rozdíl. Podrobnější
příčinu jeho kolísání tyto časovače nerozlišují. Čas správy paměti
GC se změnil o +7,35 a −7,65 s a je už zahrnut v časech řešení.

## Údržba, práce a paměť

Při 172 891 párových voláních klesla průměrná cena L včetně údržby
z 280,91 na 6,32 µs. Počet navštívených sloupců klesl z 59 381 488 642
na 186 670 345 (−99,69 %). Počet strukturálních mimodiagonálních
položek byl v každém běhu stejný, 204 981 103.

| Údržba kandidáta | Pár 1 | Pár 2 |
|---|---:|---:|
| Vyhledání a kontrola platnosti (ms) | 179,83 | 189,37 |
| Sestavení seznamu (ms) | 28,12 | 27,70 |
| Celkem (ms) | 207,94 | 217,07 |
| Počet sestavení | 721 | 721 |
| Nejvíce uložených indexů | 5 937 | 5 937 |
| Kapacita pole (bajty) | 52 248 | 52 248 |

Seznam drží čísla sloupců s položkou pod diagonálou v původním pořadí.
Při změně ověření L se znovu sestaví při prvním použití. Přitom
přeskakuje úseky po 64 sloupcích s jedinou položkou v každém sloupci.
Počet sestavení se vztahuje pouze na faktory použité párovým FTRANem.
Kontrolu totožnosti polí CSC a jejich rozměrů provádí při každém použití.
Při neplatném ověření nebo příliš zaplněné L zůstává původní smyčka.
V měřených řešeních byly splněny podmínky pro seznam při každém volání.

Nenašel jsem zbytečnou kopii, další řešení soustavy ani úplný průchod
maticí při běžné substituci. Předchozí zkoušky na 96 společných stavech
nezjistily po zahřátí žádné alokace jádra. V celém řešení se počet alokací
změnil o +698 a −608 z přibližně 2,20 miliardy. Objem přidělené paměti
se změnil o +549 328 a +211 504 bajtů z přibližně 343 GB.
Špičková rezidentní paměť se změnila o +144,0 a −129,8 MB.
Při případné integraci je třeba zachovat vazbu seznamu na platné
ověření faktoru a oddělit stav souběžných řešení. Experiment měří
jeden sériový běh v procesu.

## Ověření

Po ověření zdrojů, podkladů, vstupu a nastavení se převzaly uložené
audity reference. [Měřené jádro](kernel.jl) má shodný SHA-256 jako
varianta `index` v předchozím experimentu. [Časovače](candidate.jl)
měří i práci s již existujícím záznamem o platnosti L.
Prošlo 1 182 cílených kontrol a na prvních 960 pivotech zvláštního
kontrolního běhu se všech 960 výsledků párové substituce bitově shodovalo
s původní smyčkou. Čtyři úplné běhy neprováděly toto dodatečné přehrání.

Všechny čtyři běhy skončily optimálně po 172 925 iteracích a 744
refaktorizacích s původní certifikací. Shodují se vstup, nastavení,
monitor BTRANu, všech 2 883 kontrolních bodů, bity cíle i otisk
primárního řešení. Numerické kontroly, tolerance i záložní cesty
zůstaly zachované.

[Souhrn](results/summary.json) · [Kontrolní běh](results/medium-index-0.validated.json) ·
[Reference 1](results/medium-reference-1.toml) · [Seznam 1](results/medium-index-1.toml) ·
[Seznam 2](results/medium-index-2.toml) · [Reference 2](results/medium-reference-2.toml)

Ověření z kořene pracovní kopie na výchozím commitu

```sh
python3 -B diagnostics/ft-paired-lower-full/run.py --verify
julia --startup-file=no -O1 -g0 --check-bounds=yes diagnostics/ft-paired-lower-full/fixtures.jl
```
