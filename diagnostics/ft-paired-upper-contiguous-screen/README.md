# Souvislé úseky v párovém FTRANu na medium.mps

Reference je přímý FT `0e1dec2c`. Jeden živý běh
`medium.mps` při FT/240 na jádře 2 ARM64 s jedním vláknem Julie
a BLAS poskytl 96 stavů. Vzorky pocházejí z osmi částí řešení
po 24 000 párových voláních. Každý stav obě varianty přehrály
osmkrát v každém ze dvou obrácených pořadí. Před každým přehráním
se obnovily stejné dvě pravé strany mimo měřený úsek.

Kandidát používá přímé indexování v blocích nejméně osmi
sousedních sloupců, kde fyzický i výstupní index rostou o jednu.
Všechny čtyři výstupní a pracovní vektory se zapisují ve stejném
pořadí. Kratší bloky používají dosavadní smyčku. Způsobilost
pole, dílčí substituce, dělení Float64 a původní záložní cesty
řešiče jsou společné s referencí.

## Časy na párové volání

| Fáze | Reference → kandidát (ms) | Kandidát → reference (ms, R → K) |
|---|---:|---:|
| Dělení a výstup odloženého úseku | 0,598 → 0,486 | 0,608 → 0,487 |
| Zbývající substituce U | 1,481 → 1,445 | 1,351 → 1,376 |
| Zápis zbytku výstupu | 0,125 → 0,126 | 0,125 → 0,126 |
| Celkem v přehrání | 2,204 → 2,057 | 2,084 → 1,988 |

| Párová volání ve vzorku | Pokrytí úseků v odložené části | Dělení s výstupem, změna v párech (%) | Zbytek substituce, změna v párech (%) | Údržba na volání (µs) |
|---|---:|---:|---:|---:|
| 1–2 828 | 99,92 % | −25,47 / −31,51 | −12,42 / −9,68 | 4,23 |
| 24 001–26 828 | 98,95 % | −22,82 / −24,39 | −3,71 / +1,08 | 5,94 |
| 48 001–50 828 | 97,81 % | −21,18 / −21,87 | −2,11 / +0,21 | 10,16 |
| 72 001–74 828 | 97,07 % | −23,58 / −21,04 | −3,28 / +2,26 | 14,65 |
| 96 001–98 828 | 96,39 % | −20,95 / −20,00 | −0,60 / +5,24 | 20,49 |
| 120 001–122 828 | 93,02 % | −11,46 / −13,51 | −2,20 / +0,98 | 30,12 |
| 144 001–146 828 | 91,57 % | −10,02 / −11,70 | −4,07 / +2,96 | 32,40 |
| 168 001–170 828 | 90,53 % | −9,21 / −8,84 | −1,38 / +0,12 | 34,74 |

Údržba na všech 172 891 párových voláních zabrala
3,002 s včetně zaznamenání potvrzení rotace.
Evidenci úseků znovu sestavila 817krát.
Po 171 700 potvrzených rotacích stačila přírůstková
změna. Úplná obnova prochází dvě existující permutace jednou.
Přírůstková změna prochází evidenci úseků a upraví dotčený úsek
a konec. Nejvýše se evidovalo 88 289 úseků a kapacita jejich
bufferu dosáhla 4 093,5 KiB. Obě měřená jádra měla nulové alokace.

Dělení s výstupem zrychlilo v obou pořadích na 95 z 96 stavů.
Jeho průměrná úspora v obou pořadích byla 112 a 121 µs na
přehrání. Průměrná údržba po započtení všech volání stála 17,36 µs.
V závěrečném okně klesla úspora na 47–49 µs a údržba vzrostla
na 34,74 µs, takže po jejím započtení zbývalo přibližně
13–14 µs na volání z úspory dělení s výstupem. Zbývající
substituce používá v obou variantách stejnou smyčku. Změny
jejích naměřených časů se mezi pořadími liší.

## Numerické ověření

Oba výstupy a oba pracovní vektory souhlasily bitově na všech
96 vzorcích s aktuálním prototypem. Na každém
vzorku se evidence úseků porovnala s celými permutacemi.
Náhodné testy pro rotace, rozdělení úseku a odmítnutí chybné
výměny prošly 8 025 kontrolami. Živý řešič zopakoval
172 925 iterací, 744
refaktorizací a všech 2 883 bodů trajektorie
a prošel původní certifikací.

Produkční výstup živého řešiče počítala reference. Porovnání časů
v tabulce pochází z přehrání na společných stavech. Čas údržby
pochází ze skutečné posloupnosti aktualizací v živém běhu.

[Surový report](results/medium-full.toml) ·
[Souhrn](results/medium-full.summary.json) ·
[Parametry spuštění](results/medium-full.started.json) ·
[Trajektorie](results/medium-full.toml.trajectory.tsv)

Z kořene pracovní kopie lze porovnat otisky a ověřit uložené výsledky.

```sh
python3 -B diagnostics/ft-paired-upper-contiguous-screen/run.py full --verify
```

