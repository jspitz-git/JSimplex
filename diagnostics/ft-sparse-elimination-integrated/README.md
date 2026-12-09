# Přeskakování prázdných průchodů eliminace v přímém FT

Při aktualizaci Float64 použije nativní větev existující seznam dotčených
sloupců k nalezení prvního nenulového členu spike. Převádí stabilní
identifikátory sloupců na pozice po rotaci. V eliminaci stačí prázdnému
řádku jedna kontrola aktuálního spike. Tím se vynechá načtení diagonály,
porovnání pro výměnu i dělení nulového spike.

Před rotací musí cache potvrdit konečné nenulové diagonály a platný index
sloupců. Po rotaci mají všechny sloupce před posledním tutéž diagonálu jako
před rotací. Výměna smí použít jen konečný spike s větší absolutní hodnotou
než stávající diagonála. Při zneplatnění cache nebo nevhodném aritmetickém
prostředí se použije původní průchod. Původní větev pokrývá také Float32.
Podmínky přijetí pivotu, kontroly reziduí a tolerance vycházejí z připnutého
[předchozího prototypu](previous-prototype.json).

Změna přidává kontrolu metadat v nativní aktualizaci a krátký průchod
existujícím seznamem. Běžný běh používá stávající vektory, cache a seznamy.
Při auditu se původní hledání zopakuje a každá přeskočená diagonála ověří
nezávisle. Tyto kontroly a čítače patří jen do auditního režimu.

## Ověření

Cílených 12 kontrol zahrnuje chybějící, nekonečnou a NaN diagonálu,
zneplatněnou cache, Float32 a výběr začátku při záporné nule spike.
Audity `afiro`, `sc50a` a `runtime.mps` při FT/240 a `runtime.mps` při
FT/640 zopakovaly otisky pivotů, průběžných stavů a numerických kontrol.
V auditu `runtime.mps` při FT/640 se průchod 177,33 milionu pozic na začátku
nahradil průchodem 257 692 položek seznamu a odpadlo 54,79 milionu čtení
diagonály při prázdném průchodu.

| Celé řešení `runtime.mps`, FT/640 s refaktorizací při výstraze BTRANu | Reference | Integrace |
| --- | ---: | ---: |
| První pár | 104,98 s | 101,61 s |
| Obrácený pár | 105,73 s | 101,11 s |

Všechny čtyři běhy zopakovaly 31 565 iterací a 53 refaktorizací.
Pasivní režim zopakoval 31 945 iterací a 53 refaktorizací.
Čtyři měření běžela postupně na jádře 2 s jedním vláknem Julie a BLAS.
Alokovaný objem při FT/640 zůstal v obou větvích přibližně 11,92 GB.
[Souhrn a audity](results/summary.json)

Při FT/2560 na `medium.mps` zopakoval integrovaný běh 175 800 iterací,
74 refaktorizací, sedm zásahů BTRANu a všech 2 814 vzorků zaplnění U
a primární nepřípustnosti. Výsledek `OPTIMAL` prošel původní certifikací
s bitově shodným cílem a otiskem primárního řešení.
[Výsledek běhu](results/medium-2560-refactor-skip-1.toml)

## Reprodukce

Čerstvé měření potřebuje prázdný adresář `results`. Ověření stávajících
výsledků použije argument `summarize`.

```sh
python3 diagnostics/ft-sparse-elimination-integrated/run.py
python3 diagnostics/ft-sparse-elimination-integrated/run.py summarize
python3 diagnostics/ft-sparse-elimination-integrated/reproduce/audit.py
```
