# Společná první obnova seznamu U a pole znamének

Po refaktorizaci může jeden průchod obnovit prázdný seznam
aktivních sloupců U a vyplnit již existující pole znamének
diagonál. Vyžaduje se ověřené pořadí, stejná dimenze, první
zneplatněný sloupec a faktor bez aktualizací. Použije se
existující rutina obnovy s kontrolami diagonál a identit.
Pokud kontrola selže, původní obnova dostane původní prázdný
seznam a příznaky. Ostatní stavy obslouží dosavadní větve.

Znaménka se zpřístupní až při jejich původním prvním použití.
Nová obnova nebo zneplatnění je může zahodit. Zachovávají se
tak původní okamžik použití znamének, správnost obnovy podle
`f.support`, kontroly i tolerance. Čekající stav drží jednu
vazbu na stávající pořadí. Při měření na `medium.mps` se
využilo 672 z 720 připravených polí. Zbylých 48 se vyplnilo
před pozdějším zneplatněním. Běžné řešení využívá stávající
paměť a při ověřeném sloučení ušetří samostatný plný průchod
pro znaménka. Detailní porovnání obnov se provádí v režimu
`audit`. Volba `FT_FRESH_REFRESH_STATS=1` zapne čítače i při
běžném řešení.

Dva obrácené páry na `medium.mps` při FT/240 zkrátily dobu
prvních obnov o 0,79 s a 6,51 s a všech obnov o 0,59 s
a 4,68 s. Rozdíl mezi referencemi celého řešení činil
171,73 s a příspěvek změny k celému času zůstává nejistý.
Počty alokací se lišily o dvě a kumulativní objem o méně
než 1 MB z přibližně 349,62 GB.
[Měřené páry](../ft-upper-fresh-refresh/results/summary.json)

## Ověření

| Úloha a režim | Iterace | Refaktorizace | Sloučené obnovy | Využitá pole |
|---|---:|---:|---:|---:|
| afiro, FT/240, audit | 9 | 1 | 0 | 0 |
| sc50a, FT/240, audit | 33 | 1 | 0 | 0 |
| runtime.mps, FT/240, audit | 30 440 | 131 | 126 | 58 |
| runtime.mps, FT/640, audit | 31 945 | 53 | 50 | 20 |
| runtime.mps, FT/640, pasivní monitor | 31 945 | 53 | 50 | 20 |
| runtime.mps, FT/640, refaktorizace při první výstraze | 31 565 | 53 | 50 | 19 |
| runtime.mps, FT/640, vstup se záznamem trajektorie | 31 565 | 53 | 50 | 19 |

Všech sedm běhů prošlo původní certifikací.

Porovnání výpočetních definic umožňuje převzít původní
certifikaci celého `medium.mps` od měřeného kandidáta.
Oba běhy zopakovaly 172 925 iterací, 744 refaktorizací,
shodný cíl a otisk primárního řešení i 2 883 kontrolních bodů.
Cílená kontrola ověřuje i obnovu původního stavu při odmítnutí
diagonály a nepoužití zneplatněného pole znamének.
[Ověření vstupů a certifikace](results/integration-verification.json)

## Reprodukce

```sh
python3 diagnostics/ft-upper-fresh-refresh-integrated/reproduce/audit.py
julia --startup-file=no diagnostics/ft-upper-fresh-refresh-integrated/reproduce/compare-live.jl
julia --startup-file=no diagnostics/ft-upper-fresh-refresh-integrated/reproduce/branch-check.jl candidate plain
python3 diagnostics/ft-upper-fresh-refresh-integrated/verify-entrypoints.py
python3 diagnostics/ft-upper-fresh-refresh-integrated/verify-entrypoints.py verify
```
