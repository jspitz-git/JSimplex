# Samostatný FTRAN na medium.mps při FT/240

K ověření na celém řešení doporučuji **span16x4**. Při opakování na
stejných stavech a pravých stranách zlevnil U včetně výstupu o 8,43 %
a samostatný FTRAN o 5,53 %. Většinu úspory přineslo přednačtení. Velmi
blízko vychází jednodušší span16. Prototyp zůstal na aff360cd.

## Výsledky

Vážené průměry v µs na volání po zahřátí zahrnují 605 vzorků s platným
polem diagonál i 101 vzorků se záložním průchodem. Čas U začíná po
přípravě seznamu sloupců a zahrnuje kontroly připravenosti, sestupnou
substituci i zápis posledního výsledku. Samostatný FTRAN zahrnuje i L,
historii, permutace a případnou přípravu aktualizace. Na 97 vzorcích
již jednorázovou obnovu zneplatněného seznamu provedlo živé volání.

| Varianta v [kernel.jl](kernel.jl) | U s výstupem | Změna | Samostatný FTRAN | Změna |
|---|---:|---:|---:|---:|
| 0 prototype | 2 228,49 | — | 3 371,27 | — |
| 1 slots | 2 215,38 | −0,59 % | 3 359,73 | −0,34 % |
| 2 hint8 | 2 097,81 | −5,86 % | 3 243,11 | −3,80 % |
| 3 hint16 | 2 075,52 | −6,86 % | 3 220,96 | −4,46 % |
| 4 hint32 | 2 071,55 | −7,04 % | 3 213,87 | −4,67 % |
| 5 hint16x4 | 2 062,36 | −7,45 % | 3 208,33 | −4,83 % |
| 6 spans | 2 191,07 | −1,68 % | 3 336,19 | −1,04 % |
| 7 span16 | 2 044,73 | −8,25 % | 3 188,81 | −5,41 % |
| 8 span16x4 | 2 040,66 | −8,43 % | 3 184,84 | −5,53 % |

Úspora span16x4 proti prototypu v µs na volání. A označuje prototyp,
B kandidáta. Poslední sloupec udává počet vzorků s nižším průměrem B.

| Operace | Průměr | 95% interval | A před B | B před A | B rychlejší |
|---|---:|---:|---:|---:|---:|
| U s výstupem | 187,83 | 166,24 až 210,14 | 187,86 | 187,80 | 636/706 |
| FTRAN | 186,43 | 163,34 až 209,90 | 190,72 | 182,14 | 623/706 |

Na vhodných voláních klesla U z 1 456,66 na 1 236,82 µs (−15,09 %)
a FTRAN z 2 401,37 na 2 183,94 µs (−9,05 %). U byla rychlejší na
592 z 605 vzorků, ve všech čtyřech pásmech stáří po 60 krocích v průměru
o 13,78 až 15,91 %. Na záložní cestě byla změna U +0,08 % a FTRANu
+0,01 %, u obou zahrnuje interval rozdílu nulu. Z naměřeného rozdílu
na vhodných voláních vychází orientačně 8,45 s za řešení pro FTRAN
(38 853 × 217,43 µs). Čas celého řešení s kandidátem se neměřil.

## Příspěvek jednotlivých úprav

- **slots** prochází konec seznamu přímo od poslední pozice k hranici
  jednopoložkových sloupců. Pořadí i výpočet diagonály zůstávají stejné.
  Varianty **hint** navíc na ARM64 používají existující pokyn párového
  FTRANu pro přednačtení indexů a hodnot o 8, 16 či 32 pozic dopředu.
  Při platném poli bylo v této části průměrně 64 899 sloupců, z toho
  9 871 k průchodu koeficienty. I pro přeskočené nulové výsledky je
  třeba načíst diagonálu. Proti slots ušetřil hint16 v U 161,96 µs.
  Další rozdíl mezi hint16 a hint32 je neprůkazný.
- **spans** čte již udržované souvislé úseky párového FTRANu. Od osmi
  položek odvozuje fyzické i výstupní indexy z počátku úseku a vzdálenosti.
  Zachovává sestupné pořadí dělení, kontrolu každé diagonály i zápis do
  pracovního vektoru. Na začátku řešení byly úseky výhodnější než později.
  Přidání úseků k hint16x4 ušetřilo na vhodných voláních U dalších
  31,97 µs. Při chybějících nebo zastaralých údajích se čte původní mapa.
- **x4** načte až čtyři dvojice index a koeficient najednou. Odečítá
  postupně v původním pořadí i při opakování indexů. Úspora proti span16
  na vhodných voláních U byla 12,99 µs (95% interval 5,47 až 20,55 µs).
  Přes všechny vzorky jen 4,07 µs (−9,39 až 16,32 µs). Po zahrnutí zálohy
  proto nelze spolehlivě rozlišit dvě nejlepší varianty. Kombinace úseků
  s přednačtením o 32 pozic se v tomto pokusu neměřila.

## Kontroly, práce a paměť

- Živá reference se souběžně nepřepínala na kandidáty. Ve 38 853 ze
  45 131 samostatných volání prošly kontroly pole diagonál. Úseky byly
  připraveny ve 38 852 z nich. Ověřuje se zapnutý režim, stáří a totožnost
  obou map. Při přehrávání se navíc mimo časování ověřila každá položka
  úseků proti mapám. Všech 605 vhodných vzorků mělo úseky k dispozici.
  Chybějící platnost byla zvlášť testována na umělých vstupech.
- Použití úseků je pouze ke čtení. Nepřidává sestavení, obnovu, kopie ani
  trvale držené pole. Při každém vhodném volání prochází existující popisy
  úseků odzadu. Přednačtení přidá čtení budoucí pozice a nejvýše dva
  pokyny na sloupec kromě posledních 16 kroků. Nenašel jsem zbytečnou
  novou práci při aktualizaci FT ani při refaktorizaci. Na prvním vhodném
  vzorku po zahřátí vykázalo všech devět jader U 0 B alokací.
- Kontroly dostupnosti, nulových a nekonečných diagonál i NaN a záložní
  průchody zůstaly zachovány. Primární a duální tolerance 10⁻⁷, nulová
  10⁻¹². [Cílené testy](fixtures.jl) se zapnutou kontrolou mezí zahrnují
  i záporné nuly, subnormální hodnoty, překryvy a opakované cíle.
  Prošlo 26 880 kontrol v běžném režimu a po 26 881 při auditu a počítání práce.
- [Samostatné měření](cost.jl) na 343 462 sloupcích s dlouhými úseky
  a zjednodušeným koncem U má po 32 dvojicích v obou pořadích.
  [Po zahřátí](results/cost.log) klesl čas U s výstupem u řídkého vstupu
  z 1 155,82 na 953,54 µs, u hustého z 1 167,77 na 960,06 µs.
  Při neplatném poli se změnil z 3 526,87 na 3 555,68 µs. Obě varianty
  alokovaly 0 B ve všech třech případech.

## Postup

[Ověření vstupů a uložených auditů](manifest.log) zahrnuje otisky zdrojů,
vstupu i podkladů a nastavení. Julia 1.13.0 na ARM64, jádro 2, po jednom
vláknu Julie a BLAS. Duální steepest edge, FT/240, první výstraha BTRANu,
presolve a automatické škálování. Při importu se objevily výstrahy
OpenSpecFun_jll a Bzip2_jll. Zkouška 960 iterací ověřila 1 886 přehrání.

[Přehrávač](replay.jl) vybírá s pevným semenem jedno volání na skupinu
64 volání a jedno z posledních 11. Váha odpovídá velikosti skupiny.
Jde o 706 vzorků při 624 hodnotách počítadla pivotů. Na vybraném stavu
se pozastavuje GC kvůli slabým odkazům na pořadí. Po zahřátí devíti
variant a kontrole vstupu do U proběhnou dvě náhodné permutace, každá
následovaná obráceným pořadím. Celkem 2 824 časů na variantu.
Poslední přehrání reference obnovuje výsledek pro živý řešič. Všech
32 476 přehrání včetně zahřátí a obnovení mělo bitově shodný výstup a
pracovní vektor, při přípravě aktualizace také spike a směr. Kontrolovalo
se i zachování pravé strany a stavu faktoru.

Živá reference skončila jako OPTIMAL po 172 925 iteracích a 744
refaktorizacích. Souhlasí otisky pivotů, cíle, primárního řešení, monitor,
certifikace i všech 2 883 kontrolních bodů. Čas 3 700,29 s zahrnuje
diagnostiku. [Rozbor](analyze.py) používá 3 000 bootstrapových výběrů
bloků čtyř sousedních vzorků. Intervaly zachycují rozptyl v jednom procesu,
bez korekce na výběr nejlepší z osmi variant.

[Časy v ns](results/medium.toml.samples.tsv) · [Souhrn](results/summary.json)
· [Výsledek](results/medium.toml) · [Příkaz a nastavení](results/medium.started.json)

Ověření z kořene pracovní kopie na aff360cd

```sh
python3 -B diagnostics/ft-single-upper-tail-screen/verify.py
python3 -B diagnostics/ft-single-upper-tail-screen/analyze.py
(cd diagnostics/ft-single-upper-tail-screen && sha256sum -c SHA256SUMS)
```
