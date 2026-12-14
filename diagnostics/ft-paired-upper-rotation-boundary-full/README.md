# Sloučení párové substituce U a výstupu na celém medium.mps

Reference je přímý FT `35f1e0c5` s koncovou obnovou pole diagonál.
Kandidát odkládá dělení ověřeného počátečního úseku jednopoložkových
sloupců do stávající výstupní permutace. Hranice využívá potvrzenou
rotaci a obnovu dotčených diagonál. Při ztrátě ověření se použije
původní substituce. Hodnoty ve výstupních a pracovních vektorech,
původní kontroly a tolerance jsou zachované.

`medium.mps` při FT/240, jádro 2 ARM64, jedno vlákno Julie a jedno
vlákno BLAS, dual steepest edge a refaktorizace při první výstraze
monitoru BTRANu. Čtyři samostatné procesy běžely postupně, každý
po vlastním zahřátí. Krátké zkoušky pouze kontrolují nastavení a
trajektorii před měřením celých běhů.

| Pořadí | Substituce U s výstupem R → K (s) | Údržba pole a hranice R → K (s) | Celé řešení R → K (s) |
|---|---:|---:|---:|
| Reference, kandidát | 584,422 → 572,045 (−2,12 %) | 2,673 → 2,810 | 3 984,503 → 3 902,263 (−2,06 %) |
| Kandidát, reference | 589,676 → 577,285 (−2,10 %) | 2,707 → 2,845 | 3 901,646 → 3 897,671 (−0,10 %) |

Čas údržby zahrnuje přípravu pole a jeho publikaci po obnově podle
`f.support` nebo koncové části. Samostatně měřitelné operace údržby
hranice, tedy odvození po rotaci a omezené prodloužení v existujícím
poli, zabraly 0,186 a 0,181 s. Tento čas je součástí společné
údržby. Změny hranice prováděné přímo při zápisu diagonál jsou
zahrnuty ve společném čase údržby. Společná údržba vzrostla
o 0,136 a 0,138 s. Čistá úspora substituce, výstupu a údržby byla
12,24 a 12,25 s. Úspora celého řešení se mezi páry lišila
z 82,24 na 3,98 s.

Oba kandidáti sloučili výstup s dělením ve všech 172 517
způsobilých párových voláních. Na úsek připadlo 28,24 % a 28,27 %
z 59 381 488 012 návštěv sloupců. Při prodloužení hranice se
přečetlo přibližně 8,21 milionu položek pole na běh, průměrně 47,8
na přírůstkovou obnovu a nejvýše 64 na jednu obnovu. Kandidát
využívá vlastněné výstupní vektory a stávající pole diagonál.
Celkový objem alokací se v páru lišil o méně než 1 MB z přibližně 343 GB.

Všechny čtyři běhy skončily jako `OPTIMAL` a prošly původní
certifikací. Souhlasilo 172 925 iterací, 744 refaktorizací, bity cíle,
otisk primárního řešení, výsledek monitoru BTRANu a všech 2 883
kontrolních bodů trajektorie. Před měřením každého procesu prošlo
48 syntetických porovnání včetně případů původní záložní cesty.

[Ověřené výsledky](results/summary.json) ·
[Krátké měření s údržbou hranice](../ft-paired-upper-rotation-boundary-screen/README.md)

Příkaz z kořene repozitáře ověří uložené protokoly a otisky.

```sh
python3 -B diagnostics/ft-paired-upper-rotation-boundary-full/run.py verify
```
