# Obnova seznamu U podle sloupců spike v přímém FT

Po započaté aktualizaci může nový stav zveřejnit jen jedna
ze dvou sledovaných cest a až po úspěšném dokončení.
Před aktualizací musí být index sloupců čistý a plný a
pole znamének platné. Dokončení zaznamená věk historie
a začátek rotace do stávajícího kontextu.

Obnova použije stávající `f.support` a poslední sloupec.
Nejprve ověří pozici, nenulovost a konečnost každé
dotčené diagonály i původní přesný test identity. Znaménka
zapíše až po těchto kontrolách. Pokud se stav neshoduje
s jednou dokončenou aktualizací, seznam je částečný, cache
neplatná, objeví se identita či chybná diagonála nebo
seznam není dost krátký, použije se úplná obnova od
původní hranice se stejnými vstupními daty.

Stav přidává dva údaje typu `Int` na již vlastněný kontext.
Před a po sledované aktualizaci proběhne kontrola tohoto
stavu. V rychlé větvi se dvakrát projde jen seznam spike.
Za běžného chodu se neprovádí ověřovací opakování, podrobné
časování ani dodatečný průchod celým faktorem. Režim
`audit` porovnává výsledek rychlé obnovy s původní obnovou.
Volba `FT_SUPPORT_REFRESH_STATS=1` zapne čítače i v režimu
`plain`. Stávající numerické kontroly, tolerance a režimy
monitoru BTRANu se při integraci zachovávají.

## Měření před integrací

Na `medium.mps` při FT/240 se čas obnovy v obrácených
párech snížil o 91,05 % a 89,02 %. Celé řešení zrychlilo
o 12,82 % a 6,52 %. Audit všech 2 359 použití rychlé
větve v prvních 2 400 pivotech potvrdil shodu seznamu
i znamének. Při měření přibylo přibližně 173 tisíc
alokací (5–6 MB kumulativně z přibližně 349,6 GB).
Čas mimo obnovu kolísal. [Dva obrácené páry a audit](../ft-upper-support-pairs/README.md)

## Ověření integrace

| Úloha a režim | Iterace | Refaktorizace | Zkrácené obnovy |
|---|---:|---:|---:|
| afiro, FT/240, audit | 9 | 1 | 0 |
| sc50a, FT/240, audit | 33 | 1 | 0 |
| runtime.mps, FT/240, audit | 30 440 | 131 | 475 |
| runtime.mps, FT/640, audit | 31 945 | 53 | 84 |
| runtime.mps, FT/640, pasivní monitor | 31 945 | 53 | 84 |
| runtime.mps, FT/640, refaktorizace při první výstraze | 31 565 | 53 | 84 |
| medium.mps, FT/240, refaktorizace při první výstraze | 172 925 | 744 | 165 143 |

Všechny běhy skončily jako `OPTIMAL`, prošly původní
certifikací a zopakovaly příslušné archivní výsledky.
Audity jednotkového BTRANu porovnaly každé použití rychlé
obnovy s úplnou obnovou. Pasivní i aktivní monitor
zopakovaly výsledky sledování a zásahů. U `medium.mps`
se shodovalo také všech 2 883 kontrolních bodů
a počet ověřených sloupců v rychlé větvi.
[Ověření vstupů a certifikace](results/integration-verification.json)

## Reprodukce

```sh
python3 diagnostics/ft-upper-support-integrated/reproduce/audit.py
python3 diagnostics/ft-upper-support-integrated/verify-entrypoints.py
python3 diagnostics/ft-upper-support-integrated/verify-entrypoints.py verify
```
