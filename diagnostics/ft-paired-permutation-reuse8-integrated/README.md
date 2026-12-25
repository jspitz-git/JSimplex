# Převzetí vektoru po L pro substituci U v párovém FTRANu

[Integrovaná smyčka reuse8](reproduce/reuse8.jl) pracuje po přehrání
historie FT. V proloženém párovém FTRANu pro Float64 na ARM64 může
substituce U převzít soukromý pracovní vektor po L. První složka se
současně ukládá do spike. Příprava pravých stran, substituce L a U,
aktualizace i refaktorizace zůstávají beze změny.

## Podmínky převzetí

[Zapojení do prototypu](reproduce/loader.jl) zachovává podmínky pro
sloučenou permutaci včetně typů, délek, překryvů, dosud nezveřejněného
spike a výluky auditu adaptivního FTRANu. Pole jsou při práci s ukazateli
chráněna pomocí `GC.@preserve`.

- Pro souvislou osmici musí všechny zdrojové a cílové indexy odpovídat
  stejnému ověřenému intervalu. Inverze se ověřuje pro každý cílový index.
  Ostatní řádky včetně zbytku mají jednotlivé kontroly mezí.
- U osmic samých nul se zachovávají znaménka obou složek. Ostatní hodnoty
  procházejí původní redukcí SIMD včetně kontrol konečnosti a počtů nenul.
- Dvojice s rozdílným zdrojovým a cílovým indexem se odloží spolu s cílem.
  Po úspěšném ověření celé inverze jsou cíle jednoznačné. Teprve poté
  lze bezpečně zapsat odložené hodnoty i při cyklickém přesunu.
- Při více než 1 024 rozdílech, chybě inverze nebo překryvu zdroje s mapami
  se použije [fixed](../ft-paired-permutation-fixed-integrated/reproduce/fixed.jl)
  s nedotčeným vstupem. Při neplatné inverzi se spike znovu načte z hotového
  výstupu, takže u opakovaného cíle platí poslední zápis. Při nesplnění
  podmínek sloučení zůstává původní nesloučená cesta.

Závěrečná kontrola směru a spike před zveřejněním zůstala zachovaná.
Primární i duální tolerance jsou 10⁻⁷ a nulová tolerance 10⁻¹².

## Práce a paměť

Při úspěšném převzetí kontrola kódu nezjistila zbytečný úplný průchod,
kopii vektoru ani další řešení s bází. Místo zápisu všech dvojic do druhého
vektoru se zapíše nejvýše 1 024 odložených dvojic. Na nesouvislých osmicích
se indexy mohou číst dvakrát. Při návratu na fixed se může opakovat až celý
průchod. Druhý pracovní vektor zůstává pro zálohu. Každá úloha Julie,
která tuto cestu použije, si jednou vytvoří a ponechá 24 KiB dat navíc
pro 1 024 indexů a dvojic. Kapacita nezávisí na rozměru ani stáří historie.

[Samostatné měření](cost.jl) zahrnulo kontroly i zápis spike na ARM64
při 343 462 řádcích, 64 párů v každém pořadí po zahřátí. Obnovení vstupu
i ověření výsledků proběhlo mimo měřený úsek. [Obě smyčky](results/cost.txt)
alokovaly po zahřátí 0 B na volání. Časy jsou průměry obou pořadí v µs.

| Hustota každé pravé strany | Rozdílů map | fixed | reuse8 |
|---|---:|---:|---:|
| 0,1 % | 120 | 317,98 | 229,76 |
| 100 % | 120 | 310,46 | 332,31 |
| 0,1 % s návratem na fixed | 343 462 | 300,84 | 307,13 |

Výhoda se projevila u řídkých vstupů s malým počtem přesunů. U hustých
vstupů byl průchod dražší. Poslední řádek měří časný návrat při překročení
limitu už na 1 025. řádku. Při pozdním návratu může být dodatečná práce větší.

V [předchozích dvou obrácených párech](../ft-paired-permutation-reuse8-full/README.md)
na celém medium.mps při FT/240 klesla průměrná doba permutace se spike
z 64,36 na 46,40 s a párového FTRANu z 540,15 na 521,15 s. Převzetí
se použilo ve všech 172 891 voláních každého běhu reuse8. Celkový čas
klesl z průměrných 3 616,97 na 3 564,57 s. Z úspory 14,26 a 90,56 s
v jednotlivých párech připadlo 0,86 a 65,96 s na části mimo párový FTRAN.
Velikost úspory celého řešení je proto nejistá.

## Ověření

[Porovnání výpočetních definic](reproduce/compare-live.jl) ověřuje
specializaci měřené varianty 5 na osm řádků s převzetím vektoru,
včetně místa zapojení, kontrol a záložních cest. [Cílené testy](reproduce/fixtures.jl)
kontrolují výběr skutečného vstupu U, bity obou složek a spike,
příznaky, počty, neplatné indexy, opakované cíle, vady inverze,
překryvy, hraniční velikosti a překročení kapacity.

[Ověřovač měření](reproduce/measured.py) ověřuje zdroje, vstup, nastavení,
příkazy a výsledky obou párů proti [předchozímu manifestu](previous-prototype.json).
Všechny čtyři běhy měly shodný otisk 172 925 pivotů, 744 refaktorizací,
2 883 shodných kontrolních bodů a původní závěrečnou certifikaci.
Po ověření shody výpočetních definic přebíráme certifikát druhého úplného
běhu reuse8. Při novém ověření na [prvních 2 400 pivotech](results/medium-prefix.toml)
medium.mps při FT/240 převzala substituce U pracovní vektor ve všech
2 400 případech. Před U všechny permutace včetně spike odpovídaly
skalárnímu výpočtu. Prošlo i 25 kontrol po U. Kopie před permutací
pro tento test vzniká pouze v ověřovacím vstupu. Položka `paired_permutation_reuse8` potvrzuje instalaci,
`paired_permutation_reuse8_prefix_uses` počítá převzetí v ověřovaném prefixu.

[Záznam ověření](results/integration-verification.json) zahrnuje také afiro,
sc50a, runtime.mps při FT/240 a FT/640, pasivní monitor i refaktorizaci
při výstraze BTRANu. Ověření uložených podkladů a samostatné měření lze
spustit z kořene pracovní kopie.

```sh
python3 -B diagnostics/ft-paired-permutation-reuse8-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-paired-permutation-reuse8-integrated/cost.jl
```
