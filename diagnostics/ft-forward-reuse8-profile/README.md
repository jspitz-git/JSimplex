# Rozklad FTRANu na medium.mps při FT/240 s reuse8

FTRAN zabral **896,76 s z 3 911,85 s** řešení (22,92 %). Substituce U
s výstupem tvořila 635,84 s, tedy 70,90 % FTRANu a 16,25 % celého řešení.
Největší samostatná položka je koncová část párové substituce U (298,76 s).
Jako první pokus doporučuji použít platné pole diagonál a ověřený začátek
U také při samostatném FTRANu.

## Časy po jednotlivých fázích

Časy jsou v sekundách. Poslední dva sloupce udávají průměr na jedno
volání příslušné cesty v µs včetně volání, která daný krok vynechala.
Pomlčka označuje fázi, která se na cestě samostatně neprovádí.
Součty a procenta vycházejí z původních časů v ns.

| Fáze | Samostatný | Párový | Celkem | % FTRANu | % řešení | µs samostatný | µs pár |
|---|---:|---:|---:|---:|---:|---:|---:|
| Příprava slotu spike | 6,70 | 0,15 | 6,85 | 0,76 | 0,18 | 148,42 | 0,87 |
| Úprava velikosti párových bufferů | — | 0,03 | 0,03 | <0,01 | <0,01 | — | 0,19 |
| Vstupní permutace, škálování, hustota | 22,34 | 63,63 | 85,97 | 9,59 | 2,20 | 495,00 | 368,04 |
| Kontroly pro L | 0,47 | 0,54 | 1,01 | 0,11 | 0,03 | 10,47 | 3,10 |
| Substituce L | 8,91 | 1,14 | 10,05 | 1,12 | 0,26 | 197,46 | 6,57 |
| Synchronizace historie | 1,06 | 0,03 | 1,09 | 0,12 | 0,03 | 23,58 | 0,17 |
| Přehrání historie | 0,22 | 0,99 | 1,21 | 0,13 | 0,03 | 4,93 | 5,71 |
| Permutace před U včetně zápisu spike | 21,68 | 51,07 | 72,76 | 8,11 | 1,86 | 480,48 | 295,40 |
| Aktivní sloupce U včetně případné obnovy | 38,20 | 0,03 | 38,22 | 4,26 | 0,98 | 846,36 | 0,16 |
| Příprava pole diagonál | — | 2,45 | 2,45 | 0,27 | 0,06 | — | 14,18 |
| Údržba souvislých úseků | — | 2,98 | 2,98 | 0,33 | 0,08 | — | 17,23 |
| Substituce U mimo odložený začátek | 204,34 | 298,76 | 503,09 | 56,10 | 12,86 | 4 527,60 | 1 728,02 |
| Dělení a výstup na začátku U | — | 90,34 | 90,34 | 10,07 | 2,31 | — | 522,52 |
| Ostatní výstupní zápisy | 17,25 | 25,16 | 42,40 | 4,73 | 1,08 | 382,14 | 145,50 |
| Kontrola konečnosti a zveřejnění spike | 1,68 | 34,36 | 36,04 | 4,02 | 0,92 | 37,21 | 198,76 |
| Zbývající čas uvnitř obou cest | 0,35 | 1,91 | 2,26 | 0,25 | 0,06 | 7,86 | 11,03 |
| **Celkem** | **323,21** | **573,56** | **896,76** | **100,00** | **22,92** | **7 161,52** | **3 317,45** |

Samostatná cesta měla 45 131 volání, párová 172 891 volání pro dvě pravé
strany. V samostatné cestě připadlo z času permutace před U 18,97 s na
přesun a zjištění hustoty a 2,72 s na samostatný zápis spike. V párové
cestě je zápis spike sloučený s přesunem a všechna volání převzala
pracovní vektor po L a přehrání historie.

Samostatná substituce U zpracovává celý aktivní seznam. V párové cestě se
u 172 517 volání přesunulo dělení v počátečním úseku jednopoložkových
sloupců do výstupní smyčky. Průměrná délka tohoto úseku při jeho použití
činila 288 261 sloupců. Čas 298,76 s zahrnuje i 374 volání bez odkladu,
kdy se substituce provede nad celým seznamem. Do výstupního zápisu patří
výsledky i pracovní vektory. Příprava pole diagonál a údržba úseků jsou
započteny samostatně, případná práce uvnitř obnovy aktivního seznamu U
zůstává v čase této obnovy.

## Kde začít další měření

### 1. Samostatná substituce U s již připravenými diagonálami

| Rozměr a účel volání | Počet | Celkem (s) | U (s) | Aktivní seznam U (s) | Platné pole diagonál |
|---|---:|---:|---:|---:|---:|
| 343 462 řádků, pomocný výpočet | 39 671 | 229,39 | 165,57 | 2,62 | 38 853 |
| 586 972 řádků, pomocný výpočet | 83 | 1,07 | 0,72 | 0,15 | 0 |
| 586 972 řádků, s přípravou spike | 5 377 | 92,75 | 38,05 | 35,43 | 0 |

U 97,94 % pomocných volání nad redukovanou úlohou již existovalo platné
pole pro stejný faktor, U, pořadí a stáří historie. U všech 38 853 takových
volání byl ověřený počáteční úsek neprázdný. Měl průměrně 278 784 z 343 462
sloupců (81,17 %). Substituce U v těchto voláních trvala 162,23 s. Jde o čas
celé substituce v dané skupině. Podíl sloupců nelze převést přímo na podíl
času, protože ostatní sloupce mohou mít mnoho koeficientů.

[Dnešní samostatná smyčka](../ft-ftran-history-integrated/reproduce/stages.jl)
načítá sloupec a hledá jeho diagonálu i v již ověřeném začátku.
Doporučený pokus je nejprve provést koncovou část beze změny a u ověřených
jednopoložkových sloupců použít přímé dělení z [pole diagonál](../ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl).
Začal bych jen čtením existujícího pole bez jeho obnovy při samostatném volání.
Při neplatnosti nebo nesplnění kontrol zůstane celá původní cesta.
Teprve potom má smysl zkusit spojení dělení s výstupem po vzoru párové
větve. Je potřeba zachovat obsah pracovního vektoru a výstupu, připravený
spike a pořadí odčítání v koncové části. Úspora zatím není změřená.

### 2. Koncová část párové substituce U

[Párová smyčka](../ft-paired-upper-lookahead-integrated/reproduce/lookahead.jl)
kontrolovala v průměru 55 824 aktivních sloupců na pár mimo odložený
začátek. Ve všech 172 891 případech bylo povoleno přeskakování nul
pro první pravou stranu, pro druhou ani jednou. Další diagnostika by měla
rozlišit důvody zamítnutí druhé strany a změřit skutečné počty průchodů
koeficienty pro jednu i obě složky. Tento profil měří délky seznamů.
Neurčuje, kolik koeficientů bylo možné bezpečně přeskočit.

### 3. Obnova seznamu U v původním rozměru

Z 38,20 s získávání aktivního seznamu U při samostatných voláních připadlo
35,43 s na 5 377 volání s přípravou spike v původním rozměru. V 5 342
z nich byl seznam při vstupu označen k obnově. Zde bych dále oddělil
úplnou a částečnou obnovu a jejich příčiny. Samotné přehrání historie
v obou cestách trvalo jen 1,21 s, včetně synchronizace 2,30 s.

## Souvislosti a ověření

[Starší profil](../ft-forward-phase-profile/README.md) z commitu `8f3466ec`
uváděl 1 500,59 s (35,09 % řešení). Při seskupení s výstupem pro srovnatelnost
klesl zaznamenaný čas párové substituce U z 884,88 na 414,25 s.
Samostatná substituce U s výstupem vyšla na 221,58 s proti 196,13 s.
Jde o dva různé profilované běhy, takže tyto rozdíly samy o sobě nedokládají
zrychlení ani regresi. V aktuálním běhu byly i některé nezměněné úseky
pomalejší než při [posledním měření reuse8](../ft-paired-permutation-simd8-full/README.md).
Například celý párový FTRAN tehdy zabral 509,38 až 518,01 s.

- Prototyp `d8ad57f2`, Julia 1.13.0 ARM64, jádro 2, jedno vlákno Julie i BLAS.
  Float64, dual steepest edge, FT/240, refaktorizace při první výstraze
  BTRANu, presolve, automatické škálování. Primární i duální tolerance 10⁻⁷,
  nulová tolerance 10⁻¹². Nastavení, zdroje, vstup a původní záznamy se
  ověřily proti [manifestu](../current-direct-ft.json).
- Po zkoušce 960 iterací doběhl celý výpočet do stavu OPTIMAL po 172 925
  iteracích a 744 refaktorizacích. Souhlasil otisk všech pivotů včetně bitů
  obou kroků, všech 2 883 kontrolních bodů zaplnění U a primární nepřípustnosti,
  bity cíle 22 389 455,645278454, otisk primárního řešení, výsledky monitoru
  bez časů vzorků i původní závěrečná certifikace. K záložní substituci L
  ani k záložnímu párovému výpočtu nedošlo.
- Zahřátí 29,27 s je mimo řešení. Čas řešení obsahuje GC 190,56 s a čas
  kompilace 0,019 s. Časy fází zahrnují případná přerušení a režii měření.
  Příprava pravých stran mimo jádra a pozdější spotřeba výsledku v přepočtu
  vah jsou mimo profil FTRANu. Jde o jeden celý běh s měřením fází.
- [Profilování](profile.jl) obaluje stávající fáze čtením hodin a přidává
  čítače včetně rozdělení podle rozměru a požadavku na přípravu spike.
  Na hranicích fází čte existující údaje v konstantním čase. Nepřidává
  průchod vektorem, kopii vstupů ani další řešení s bází. [Otisk pivotů](pivots.jl)
  využívá vyhrazených 14 MB stejně jako v předchozích měřeních. Při načítání
  balíků Julia vypsala varování o importech StyledStrings, OpenSpecFun_jll
  a Bzip2_jll. Oba běhy prošly numerickými kontrolami.

[Tabulka CSV](results/phases.csv) · [Souhrn včetně skupin](results/medium-forward.summary.json)
· [Surový report](results/medium-forward.toml) · [Průběh](results/medium-forward.toml.trajectory.tsv)
· [Parametry](results/medium-forward.started.json)

Ověření uložených podkladů z kořene pracovní kopie na commitu `d8ad57f2`

```sh
python3 -B diagnostics/ft-forward-reuse8-profile/run.py all --verify
python3 -B diagnostics/ft-forward-reuse8-profile/analyze.py
```
