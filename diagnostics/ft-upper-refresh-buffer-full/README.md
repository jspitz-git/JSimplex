# Měření převzetí bufferu a hromadného zápisu na celém medium.mps

Reference je aktuální přímý FT z commitu `0addc829`. Kandidát používá převzetí bufferu a hromadný zápis ověřené v [předchozím měření](../ft-upper-refresh-buffer-screen/README.md). V obou variantách je FT/240, dual steepest edge, jedno vlákno Julie a BLAS a refaktorizace při první výstraze monitoru BTRANu. Primární a duální tolerance jsou 10⁻⁷ a nulová 10⁻¹².

Běhy na jádře 2 jdou postupně ve dvojicích reference → kandidát a kandidát → reference. Čas celého řešení začíná po zahřátí a zahrnuje certifikaci. Čas obnovy U sčítá dobu obnovy zneplatněného seznamu v `DiagonalSigns.dirty!` a dobu případného samostatného sestavení znamének. Doba společné obnovy seznamu a znamének je započtená jednou. První spojené obnovy se navíc evidují zvlášť. Měřené běhy nepoužívají přehrání stavů.

Každý běh musí projít původní certifikací a zopakovat počet iterací, refaktorizace, cíl, otisk primárního řešení, výsledky monitoru a archivní trajektorii. Startovní doklad zaznamenává vstup, zdrojové hashe, příkaz, nastavení i jádro. Měření skončí při prvním selhání některé kontroly.

## Výsledky

| Pořadí běhů | Všechny obnovy U, reference → kandidát | První spojené obnovy, reference → kandidát | Celé řešení, reference → kandidát |
|---|---:|---:|---:|
| Reference → kandidát | 43,47 → 36,36 s (−16,36 %) | 8,23 → 2,32 s (−71,86 %) | 4 261,34 → 4 242,43 s (−0,44 %) |
| Kandidát → reference | 40,39 → 35,92 s (−11,05 %) | 6,18 → 2,31 s (−62,68 %) | 4 250,23 → 4 225,54 s (−0,58 %) |

V každém běhu bylo 178 271 obnov zneplatněného seznamu, 720 prvních spojených obnov a 50 samostatných sestavení znamének. Kandidát v každém běhu převzal buffer 716krát a hromadně sestavil seznam při 715 prvních obnovách. Kumulativní objem alokací celého řešení klesl z 349,62 GB na 342,64 GB v obou párech. Čas celého řešení klesl o 18,91 s a 24,69 s. Přímo změřená úspora v obnově U činila 7,11 s a 4,46 s. Zbývající časový rozdíl tímto měřením nelze připsat konkrétní části řešiče.

Všechny čtyři běhy skončily jako `OPTIMAL` a prošly původní certifikací. Každý zopakoval 172 925 iterací, 744 refaktorizací, bitovou hodnotu cíle, otisk primárního řešení, výsledky monitoru BTRANu a všech 2 883 kontrolních bodů archivní trajektorie. Ověření startovních a koncových dokladů potvrdilo pořadí a stejnou afinitu bez souběhu měřených běhů.

[Souhrn obou párů](results/summary.json) · [Výpis fronty](results/queue.log)

## Reprodukce

Příkaz spusťte z kořene pracovní kopie. Výstupy lze přesměrovat proměnnou `FT_FULL_RESULTS`.

```sh
export FT_FULL_RESULTS=$(mktemp -d)
mkdir "$FT_FULL_RESULTS/depot"
export JULIA_DEPOT_PATH="$FT_FULL_RESULTS/depot:$HOME/.julia"
python3 -B diagnostics/ft-upper-refresh-buffer-full/run.py
```
