# Zachování hranice při výměnách řádků na celém medium.mps

Reference je přímý FT `ff8e3958` se sloučenou substitucí U a výstupem.
Při potvrzené rotaci kandidát používá posunutou hranici i po výměně
s pracovním řádkem. Původní obnova dále přezkoumá dotčené diagonály
a podle nich může hranici snížit. Při ztrátě potvrzení se použije
původní konzervativní hranice. Kontroly, tolerance a záložní
substituce mají stejné podmínky.

`medium.mps` při FT/240, jádro 2 ARM64, jedno vlákno Julie a jedno
vlákno BLAS, dual steepest edge a refaktorizace při první výstraze
monitoru BTRANu. Čtyři samostatné procesy běžely postupně, každý
po vlastním zahřátí. Krátké zkoušky předem ověřily nastavení a
trajektorii v prvních 2 400 pivotech.

| Pořadí | Substituce U s výstupem R → K (s) | Samostatná údržba hranice R → K (s) | Údržba pole a hranice R → K (s) | Celé řešení R → K (s) |
|---|---:|---:|---:|---:|
| Reference, kandidát | 583,960 → 545,143 (−6,65 %) | 0,148 → 0,116 | 2,873 → 2,860 | 3 961,290 → 3 885,710 (−1,91 %) |
| Kandidát, reference | 590,512 → 559,004 (−5,34 %) | 0,164 → 0,112 | 2,923 → 2,931 | 3 974,851 → 3 938,618 (−0,91 %) |

Úspora substituce s výstupem byla 38,82 s a 31,51 s. Úspora
celého řešení byla 75,58 s a 36,23 s. Samostatný čas hranice
měří posun po rotaci a omezenou kontrolu následujících položek.
Je součástí společné údržby, která navíc zahrnuje přípravu pole a
publikaci po obnově podle `f.support` nebo koncové části.

Pokrytí odloženého dělení vzrostlo z 28,25–28,27 % na 83,75 %
z 59 381 488 012 návštěv sloupců v každém běhu. Počet čtení při
prodloužení hranice klesl z přibližně 8,21 milionu na 172 tisíc,
tedy z průměru 47,8 na jedno čtení na přírůstkovou obnovu.
Kandidát využívá stávající pole a výstupní vektory. Objem alokací se
v jednotlivých párech lišil o méně než 0,8 MB z přibližně 343 GB.

Všechny čtyři běhy skončily jako `OPTIMAL` a prošly původní
certifikací. Souhlasilo 172 925 iterací, 744 refaktorizací, bity cíle,
otisk primárního řešení, výsledek monitoru BTRANu a všech 2 883
kontrolních bodů trajektorie.

[Ověřené výsledky](results/summary.json) ·
[Přehrání na stejných stavech](../ft-paired-upper-swap-boundary-screen/README.md)

Příkaz z kořene repozitáře ověří uložené protokoly a otisky.

```sh
python3 -B diagnostics/ft-paired-upper-swap-boundary-full/run.py verify
```
