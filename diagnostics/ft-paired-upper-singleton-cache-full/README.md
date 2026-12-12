# Ploché pole diagonál na celém medium.mps při FT/240

Čtyři celé běhy proti aktuálnímu přímému prototypu FT `25edc99c`,
sériově na jádře 2. ARM64, Julia 1.13.0, jedno vlákno Julie i BLAS.
Float64, dual steepest edge, native, legacy, automatické škálování,
presolve a refaktorizace při první výstraze monitoru BTRANu.
Primární a duální tolerance 10⁻⁷, nulová 10⁻¹².

| Pořadí | Párové U reference (s) | Párové U kandidát (s) | Údržba pole (s) | Párové U včetně údržby kandidáta (s) | Celý čas reference (s) | Celý čas kandidát (s) |
|---|---:|---:|---:|---:|---:|---:|
| Reference → kandidát | 737,69 | 465,40 | 20,28 | 485,68 | 4 234,74 | 3 955,39 |
| Kandidát → reference | 750,61 | 473,54 | 21,35 | 494,89 | 4 304,08 | 4 031,01 |

Samotná substituce U se zkrátila o 272,29 s a 277,07 s
(36,91 % v obou párech). Po započtení údržby zůstala úspora
252,01 s a 255,72 s (34,16 % a 34,07 %). Celé řešení se
zkrátilo o 279,35 s a 273,07 s (6,60 % a 6,34 %).
Čas celého řešení je měřen po zahřátí, které trvalo 26,09–28,84 s.
Čas kompilace vykázaný v řešení byl 0,013–0,015 s.

Oba kandidáti použili pole v 172 517 ze 172 891 párových substitucí.
Ve 374 párových voláních se použila původní cesta, protože stav
nesplnil podmínky pro připravené pole. Při použití pole zůstává
původní substituce také pro jednotlivé sloupce, které nemají
ověřenou jedinou konečnou nenulovou diagonálu. Každý běh
prošel stejných 59 381 488 012 aktivních sloupců U.

| Práce na údržbě | První kandidát | Druhý kandidát |
|---|---:|---:|
| Plné sestavení | 7 385 | 7 392 |
| Sloupce při plném sestavení | 2 536 466 870 | 2 538 871 104 |
| Čas plného sestavení | 19,654 s | 20,704 s |
| Přírůstková obnova | 165 135 | 165 128 |
| Dotčené sloupce při přírůstkové obnově | 5 322 235 | 5 320 627 |
| Čas přírůstkové obnovy | 0,138 s | 0,165 s |
| Ostatní měřené kontroly, vyhledání a zneplatnění | 0,486 s | 0,483 s |
| **Celkem** | **20,278 s** | **21,351 s** |

Jádro používá pole ve fyzickém pořadí stabilních identit. Při
ověřené úplné obnově podle `f.support` a posledního sloupce se
aktualizují pouze dotčené pozice. Ostatní obnovy zneplatní pole,
které se před dalším použitím sestaví na ověřeném úplném seznamu.
Zůstaly stejné kontroly, dělení, pořadí operací i záložní cesta.
Pole zabíralo 2 747 696 bajtů (8 bajtů na řádek) v obou bězích.
Kumulativní alokace celého řešiče vzrostly o 8,05 MB a 8,63 MB.
Podrobná předchozí sonda na stejných stavech naměřila v samotném
jádru nulové alokace. [Sonda a ověření po stavech](../ft-paired-upper-singleton-cache-screen/README.md)

Všechny čtyři běhy skončily jako OPTIMAL a prošly původní certifikací.
Počty 172 925 iterací a 744 refaktorizací, všech 2 883 kontrolních bodů,
bity cíle, otisk primárního řešení, nastavení i hodnoty monitoru
bez časů vzorků souhlasí s archivem. Každý proces ověřil i 12
syntetických případů. Obě časované reference jsou nové.

[Úplný souhrn](results/summary.json) · [Průběh fronty](results/queue.log)

Z kořene pracovní kopie na commitu `25edc99c` spusťte
`python3 -B diagnostics/ft-paired-upper-singleton-cache-full/run.py`.
Pro nové měření nastavte `FT_PAIRED_UPPER_RESULTS` na nový adresář.
