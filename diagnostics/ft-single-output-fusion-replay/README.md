# Sloučení dělení s výstupní permutací v samostatném FTRANu

Na medium.mps při FT/240 klesl čas U s výstupem o **4,76 %** a čas celého
samostatného FTRANu o **3,58 %**. Jde o zahřátá přehrání vybraných volání.
Při započtení pouze úspory v U na voláních se skutečným sloučením vychází
orientačně 5,34 s za řešení (38 853 × 137,41 µs). Takový rozdíl se při
měření celého řešení snadno ztratí v rozptylu. Prototyp zůstává na 7ee59806.

## Výsledky

Vážené průměry v µs na volání. Čas U začíná po přípravě seznamu sloupců,
zahrnuje kontrolu použitelnosti diagonál a končí posledním výstupním zápisem.
Celý FTRAN zahrnuje i přípravu pravé strany, L, historii a přípravu aktualizace,
pokud byla požadována. Jednorázovou obnovu zneplatněného seznamu na 97
vzorcích již provedlo živé volání před opakováním.

| Výběr | Vzorky | Operace | Reference | Sloučení | Změna |
|---|---:|---|---:|---:|---:|
| Vše | 706 | U s výstupem | 2 648,83 | 2 522,86 | −4,76 % |
| Vše | 706 | FTRAN | 3 791,09 | 3 655,36 | −3,58 % |
| Ověřený začátek U | 605 | U s výstupem | 1 774,79 | 1 637,38 | −7,74 % |
| Ověřený začátek U | 605 | FTRAN | 2 721,99 | 2 576,29 | −5,35 % |
| Záložní cesta | 101 | U s výstupem | 7 927,70 | 7 870,84 | −0,72 % |
| Záložní cesta | 101 | FTRAN | 10 248,00 | 10 172,52 | −0,74 % |

Úspora v µs na volání, A označuje referenci a B kandidáta. Intervaly
vycházejí ze 3 000 bootstrapových výběrů bloků čtyř sousedních vzorků
a popisují pouze rozptyl uvnitř tohoto procesu.

| Operace | Průměr | 95% interval | A před B | B před A | B rychlejší |
|---|---:|---:|---:|---:|---:|
| U s výstupem | 125,97 | 113,46 až 137,59 | 146,76 | 105,18 | 610/706 |
| FTRAN | 135,73 | 119,57 až 150,38 | 161,91 | 109,55 | 596/706 |

Při platném poli vychází úspora U s výstupem ve všech čtyřech pásmech stáří
historie po 60 krocích (7,09 až 8,46 %). Závěr řešení obsahuje 86 drahých
volání v původním rozměru, všechna na záložní cestě. Z toho 83 připadá na
stejný stav počítadla pivotů 172 891 s přípravou aktualizace. Vzorky tak
pokrývají 624 různých hodnot počítadla pivotů. Na záložní cestě se dělení
neslučuje, její rozdíl nelze připsat sloučení. Pokud se její přínos v obou
metrikách položí roven nule, ve vzorku zůstává úspora 4,45 % a 3,30 %.

## Kontroly a náklady

[Kandidát](kernel.jl) zachovává stávající podmínky připravenosti pole,
kontroly mezí a diagonál i pořadí všech dělení. Po původním zpracování
konce U dělí ověřený začátek v opačném směru než původní výstupní smyčka,
ukládá výsledek do pracovního vektoru a rovnou do příslušné výstupní pozice.
Výstupní indexy tvoří permutaci, což přehrávač kontroluje mimo časování.
Při neplatné diagonále dopočítá původním jádrem dosud nezpracované sloupce
a provede celý původní výstup. Při překryvu výstupu s pracovním vektorem
nebo diagonálami použije původní postup. Nezpůsobilá volání používají
původní záložní substituci i pořadí výstupu.

Nenašel jsem zbytečnou novou práci ani trvale drženou paměť. Přibyly
konstantní kontroly výstupu, odpadl samostatný průchod přes ověřené
počáteční sloupce včetně opakovaného čtení indexu a výsledku. Po zahřátí
na prvním vhodném vzorku vykázala obě jádra U s výstupem 0 B alokací.
Živá reference splnila podmínky v 38 853 ze 45 131 volání (86,09 %),
celkem pro 10 831 604 675 sloupců. Diagnostické kopie, kontroly a časovače
jsou mimo prototyp.

## Postup

- [Ověření uložených auditů](precheck.log), otisků a nastavení. Julia 1.13.0
  na ARM64, jádro 2, po jednom vlákně Julie a BLAS. Duální steepest edge,
  FT/240, první výstraha BTRANu vyvolává refaktorizaci, presolve, automatické
  škálování, primární a duální tolerance 10⁻⁷, nulová 10⁻¹².
- [Cílené testy](fixtures.jl) s kontrolou mezí prošly v běžném režimu
  (1 530 kontrol), auditu (1 531) i počítání práce (1 531). Zahrnují řídká
  i hustá data, záporné nuly, subnormální a neplatné hodnoty, překryv,
  porušenou platnost pole a záložní cestu. Zkouška na 960 iteracích
  ověřila 451 přehrání. Při importu se objevila varování OpenSpecFun_jll
  a Bzip2_jll.
- [Měření](replay.jl) volí s pevným semenem jedno volání z každé skupiny
  64 po sobě jdoucích volání a jedno z posledních 11. Váha odpovídá
  velikosti skupiny. Přehrání začínají se stejným faktorem, pravou stranou
  a volbou místa pro spike. Po dobu vzorku je pozastaven GC kvůli slabému
  odkazu na pořadí. Před měřením proběhla nezávislá kontrola každého
  slučovaného sloupce i zahřátí obou variant s kontrolou vstupu do U.
  Následují čtyři dvojice v pořadí ABBA BAAB nebo BAAB ABBA. Každá varianta
  má 2 824 časů. Poslední přehrání reference obnovuje původní výstup.
- Ve všech 7 766 přehráních včetně zahřátí a obnovení byla bitová shoda
  výstupu a pracovního vektoru, při přípravě aktualizace také spike a směru.
  Živá reference dokončila 172 925 iterací a 744 refaktorizací se stavem
  OPTIMAL. Souhlasí otisky pivotů, cíle, primárního řešení, všech 2 883
  kontrolních bodů, monitor a závěrečná certifikace. Čas 3 717,79 s zahrnuje
  diagnostiku i opakování. Samostatný běh celého řešení s kandidátem se
  neměřil.

[Souhrn](results/summary.json) · [Časy v ns](results/medium.toml.samples.tsv) ·
[Výsledek](results/medium.toml) · [Příkaz a nastavení](results/medium.started.json)

Ověření z kořene pracovní kopie na 7ee59806

```sh
python3 -B diagnostics/ft-single-output-fusion-replay/verify.py
python3 -B diagnostics/ft-single-output-fusion-replay/analyze.py
(cd diagnostics/ft-single-output-fusion-replay && sha256sum -c SHA256SUMS)
```
