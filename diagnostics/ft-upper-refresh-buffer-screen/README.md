# Opětovné využití bufferu při první obnově U

Experiment vychází z přímého FT v commitu `0addc829`. Používá `medium.mps`, FT/240 a refaktorizaci při první výstraze monitoru BTRANu. Julia a BLAS běží s jedním vláknem na jádře 2. Primární a duální tolerance jsou 10⁻⁷ a nulová 10⁻¹².

Při úspěšné refaktorizaci stejné dimenze lze vyprázdnit dřívější úplný seznam aktivních sloupců a předat jeho buffer novému faktoru. Obsah se znovu sestaví až běžným průchodem. Výpočty refaktorizace i ověření nového faktoru doběhnou před převzetím bufferu. Částečný seznam, změna dimenze a nepřipravená cache použijí původní cestu.

Hromadný zápis využije velikost již vlastněného bufferu a po jednorázovém prodloužení vektoru zapíše indexy podle stejného testu jednotkového sloupce. Kontroluje přítomnost a polohu diagonály a její nenulovost. Při odmítnutí resetuje prázdný seznam a předá jej původnímu průchodu. Stejná zůstává podmínka pro pozdější zveřejnění pole znamének.

Přehrání používá stejný faktor a před každým opakováním vrací příznaky zneplatnění. Původní varianta dostává nový prázdný buffer. Varianta s převzetím používá původní algoritmus nad převzatým bufferem. Samostatný pár s hromadným zápisem porovnává oba algoritmy nad již převzatým bufferem. Přidělení prázdného vektoru je mimo měřený úsek. Čas a alokace růstu vektoru při obnově do něj spadají. Převzetí má konstantní režii při refaktorizaci a nepřidává trvale držené pole.

## Výsledky

Prefix 6 000 pivotů zopakoval 25 refaktorizací a všech 100 archivních kontrolních bodů. Hromadný zápis bez převzetí bufferu se nepoužil ani jednou. Společný kandidát převzal buffer a použil hromadný zápis při všech 25 prvních obnovách.

Na 12 stejných faktorech proběhlo šest opakování na variantu a pořadí. Tabulka uvádí průměr na obnovu. První čas v každém řádku patří jednodušší z obou variant.

| Pořadí | Čas jednodušší varianty | Čas kandidáta | Změna |
|---|---:|---:|---:|
| nový buffer → převzetí | 8,75 ms | 3,15 ms | -64,01 % |
| převzetí → nový buffer | 19,93 ms | 3,08 ms | -84,56 % |
| převzetí → hromadný zápis | 3,12 ms | 2,89 ms | -7,38 % |
| hromadný zápis → převzetí | 3,13 ms | 2,83 ms | -9,79 % |

Převzetí při přehrání odstranilo přibližně 9,74 MB kumulativních alokací na obnovu. Obě varianty s převzatým bufferem měly v měřených dávkách nula alokací. Samotné převzetí je konstantní operace při refaktorizaci. Hromadný zápis zachovává lineární průchod a nahrazuje jednotlivé operace `push!` zápisem do předem vyhrazené paměti. Při odmítnutí musí případný rozpracovaný průchod zopakovat původní obnova. Rozptyl časů s novým bufferem byl značný. Měření celého řešení zatím chybí a čas živého prefixu zahrnuje přehrání.

[Souhrn a počty alokací](results/medium-reuse-replay.summary.json) · [Průběh řešení](results/medium-reuse-replay.toml.trajectory.tsv)

## Reprodukce

Z kořene pracovní kopie s Julií 1.13 a připravenými balíky pro archivní snapshot lze spustit cílené kontroly a přehrání.

```sh
julia --startup-file=no diagnostics/ft-upper-refresh-buffer-screen/check-bulk.jl
julia --startup-file=no diagnostics/ft-upper-refresh-buffer-screen/check-reuse.jl
export FT_SCREEN_RESULTS=$(mktemp -d)
mkdir "$FT_SCREEN_RESULTS/depot"
export JULIA_DEPOT_PATH="$FT_SCREEN_RESULTS/depot:$HOME/.julia"
python3 -B diagnostics/ft-upper-refresh-buffer-screen/launch.py replay 6000 medium-reuse-replay
python3 -B diagnostics/ft-upper-refresh-buffer-screen/summarize.py medium-reuse-replay
```

Spouštěč `diagnostics/ft-first-cluster-full-solve/reference.jl` byl obnoven ze zálohy po ověření SHA-256 proti původnímu záznamu `diagnostics/ft-medium-spike-reference/results/medium.started.json`.
