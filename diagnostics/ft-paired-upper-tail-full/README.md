# Přímý průchod zbývajícími sloupci U na medium.mps při FT/240

V obou obrácených párech vyšla varianta `direct_unroll` rychleji.
V průměru zkrátila párovou substituci U o 107,29 s (19,93 %)
a celé řešení o 97,48 s (2,47 %). Výsledek platí pro tento model,
interval refaktorizace a stroj. Dva páry ukazují směr změny,
přesnost odhadu celkového přínosu je omezená.

## Celé běhy

První pár běžel v pořadí reference → kandidát, druhý kandidát → reference.
Sloupce tabulky uvádějí vždy jako první referenci. Časy jsou v sekundách.

| Měřená část | Pár | Reference | Kandidát | Změna v s | Změna v % |
|---|---:|---:|---:|---:|---:|
| Sestupný průchod | 1 | 430,30 | 318,32 | −111,98 | −26,02 |
| Sestupný průchod | 2 | 422,05 | 318,94 | −103,11 | −24,43 |
| Párová substituce U s výstupem | 1 | 540,70 | 429,96 | −110,75 | −20,48 |
| Párová substituce U s výstupem | 2 | 536,05 | 432,21 | −103,84 | −19,37 |
| Celé řešení | 1 | 3 939,13 | 3 822,85 | −116,27 | −2,95 |
| Celé řešení | 2 | 3 951,82 | 3 873,14 | −78,68 | −1,99 |

Průměr na jedno z 172 891 párových volání klesl z 3,127 na 2,487 ms
v prvním páru a z 3,100 na 2,500 ms ve druhém. Zbytek času řešení
po odečtení U se v prvním páru snížil o 5,53 s a ve druhém vzrostl
o 25,15 s. Tím se vysvětluje rozdíl mezi úsporou na U a na celém
řešení. Příčinu kolísání ostatních částí toto měření neurčuje.

## Postup

Aktuální prototyp `9311b09e` s adaptivními souvislými úseky a kandidát
běžely jednotlivě na CPU 2 (ARM64, Julia 1.13.0, jedno vlákno Julie
a BLAS, steepest edge, FT/240 a refaktorizace při první výstraze
BTRANu). Zahřátí v každém procesu trvalo 25,68 až 28,39 s a je mimo
čas řešení. Kompilace v měřeném úseku zabrala méně než 0,014 s.
Obě reference se měřily čerstvě. Skript ověřil uložené audity, zdroje,
vstup a nastavení nezměněné reference.

Čas párové substituce U zahrnuje všechny větve po `K.prepare!`, údržbu
úseků, dělení, oba výstupy a oba pracovní vektory. Stejně jako u předchozího
měření přičítáme i předání informace o rotaci (0,25 až 0,26 s).
Přípravu pole diagonál (2,30 až 2,48 s) evidujeme zvlášť. Čas celého
řešení zahrnuje obě položky. Čas sestupného
průchodu je součástí času U. Měří se při 172 517 voláních se způsobilým
počátečním úsekem, zbylých 374 volání zachovává původní postup.

[Zkoušené jádro](kernel.jl) má shodný otisk s variantou 5 z měření na
96 stavech. [Měřicí skript](worker.jl) nahradí v kandidátovi pouze sestupnou
smyčku. Kanonické sloupce se načítají přímo. Pro dva sousední koeficienty
téhož sloupce se načtou indexy a hodnoty, pak se jednotlivě zavolá původní
operace ve stejném pořadí. Lichý člen se zpracuje samostatně. Při prázdném
sloupci, odlišné mapě nebo jiné poloze diagonály zůstává původní
`physical!`. Kontroly diagonály, zacházení s nulami i tolerance zůstaly
zachovány. Měření nemění označení aktuálního prototypu.

## Kontroly a paměť

- Před časovanými páry prošlo 48 kontrol typů sloupců včetně záložní
  cesty. Na prvních 960 pivotech souhlasilo 16 kontrolních bodů
  a při deseti porovnáních bitově souhlasily oba výstupy i oba pracovní
  vektory. Kopie pro tato porovnání se v celých bězích neprováděly.
- Všechny čtyři běhy skončily optimálně po 172 925 iteracích
  a 744 refaktorizacích. Souhlasilo všech 2 883 záznamů trajektorie,
  monitor, bity cíle, otisk primárního řešení i původní certifikace.
- V kandidátovi jsem nenašel zbytečný průchod, kopii, další řešení
  soustavy ani dodatečnou trvale drženou paměť. Zůstává stejný počet
  aritmetických operací. Předchozí izolované měření na 96 stavech vykázalo
  nulové alokace jádra. Za celé řešení přibylo 656 a 667 alokací z přibližně
  2,20 miliardy. Celkový objem alokací se změnil o +742 656 a −1 045 616
  bajtů z přibližně 343 GB. Špička rezidentní paměti se změnila o +3,3
  a −83,9 MB. Soustavný nárůst objemu paměti se neprojevil.

[Souhrn obou párů](results/summary.json) ·
[Kontrola kandidáta](results/medium-direct_unroll-0.validated.json) ·
[Reference 1](results/medium-reference-1.toml) ·
[Kandidát 1](results/medium-direct_unroll-1.toml) ·
[Kandidát 2](results/medium-direct_unroll-2.toml) ·
[Reference 2](results/medium-reference-2.toml)

Ověření uložených měření z kořene této pracovní kopie na uvedeném commitu

```sh
python3 -B diagnostics/ft-paired-upper-tail-full/run.py --verify
```
