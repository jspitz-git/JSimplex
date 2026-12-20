# Pět adres před smyčkou v párovém FTRANu na medium.mps při FT/240

Varianta `fixed` zkrátila přípravu pravých stran v obou párech, průměrně
o 10,44 s (12,46 %). Zrychlení celého řešení se nepotvrdilo. Doporučuji
před rozhodnutím o integraci prověřit navazující část párového FTRANu
při stejných stavech a se stejnými pravými stranami.

## Dva obrácené páry

[Pořadí běhů](results/queue.log) odpovídá řádkům tabulky. Časy jsou
v sekundách, sloupec na volání v mikrosekundách. Zbytek je rozdíl
celkového času a měřené přípravy. Zahrnuje časování a další režii.

| Pár | Varianta | Příprava | Na volání | Zbytek | Celé řešení | Zahřátí mimo řešení |
|---|---|---:|---:|---:|---:|---:|
| 1 | [Reference](results/medium-reference-1.validated.json) | 82,83 | 479,09 | 3 632,95 | 3 715,78 | 28,17 |
| 1 | [fixed](results/medium-fixed-1.validated.json) | 73,13 | 422,98 | 3 653,32 | 3 726,45 | 26,55 |
| 2 | [fixed](results/medium-fixed-2.validated.json) | 73,51 | 425,21 | 3 690,24 | 3 763,76 | 25,81 |
| 2 | [Reference](results/medium-reference-2.validated.json) | 84,70 | 489,88 | 3 680,07 | 3 764,77 | 28,71 |

| Změna fixed vůči referenci | Příprava | Zbytek | Celé řešení |
|---|---:|---:|---:|
| Pár 1 | −9,70 s (−11,71 %) | +20,37 s | +10,67 s (+0,29 %) |
| Pár 2 | −11,18 s (−13,20 %) | +10,17 s | −1,01 s (−0,03 %) |
| Rozdíl průměrů | −10,44 s (−12,46 %) | +15,27 s | +4,83 s (+0,13 %) |

Průměrný čas přípravy klesl z 83,76 na 73,32 s, na jedno volání
z 484,48 na 424,09 µs. Obě varianty provedly v každém běhu 172 891
párových příprav po 343 462 řádcích. Prvních sedm úseků obsahuje
po 24 000 voláních, poslední 4 891. Příprava zlevnila ve všech 16
srovnáních o 8,51 až 15,32 %. Tyto úseky pocházejí ze čtyř běhů.

Celkové průměry byly 3 740,27 a 3 745,10 s. Obě reference se lišily
o 48,99 s a oba běhy kandidáta o 37,31 s. Mimo přípravu kandidát
v obou párech ztrácel. Samotné časování přípravy nerozliší vliv
kandidáta na další operace od kolísání výkonu stroje. Rozdíl v počtu
iterací ani refaktorizací zde nevznikl.

## Nastavení a kontroly

Výchozí [prototyp SIMD](../ft-paired-rhs-simd-integrated/README.md)
na commitu `1da7892a`. Julia 1.13.0 na ARM64, jádro 2, po jednom
vlákně Julie a BLAS. Všechny běhy postupně v samostatných procesech,
duální steepest edge, FT/240 se zásahem při první výstraze BTRANu.
Tolerance primární a duální přípustnosti zůstaly 10⁻⁷ a nulová 10⁻¹².
Po ověření otisků a nastavení jsme znovu použili uložený numerický
audit. Obě časované reference jsou nové.

[Jádro](kernel.jl) je bitově totožné se souborem z
[předchozího experimentu](../ft-paired-rhs-address-screen/kernel.jl).
[Časování](timing.jl) zahrnuje podmínky zapnutí a přípravu ukazatelů.
Na ARM64 po ověření typů a délek zajišťuje společný rozsah platnost
čtení permutace a zápisu výstupu. Každý permutovaný index se dál
kontroluje před načtením škály a obou hodnot. Vektory jsou po celou
dobu použití ukazatelů chráněné pomocí `GC.@preserve`. Při dělení
nebo nesplnění podmínek se volá dosavadní příprava. Vnější kontroly,
původní záložní smyčka a závěrečná certifikace zůstaly zachované.

[Cílené testy](fixtures.jl) pokryly i neplatné indexy, rozdílné délky,
znaménkové nuly, NaN, nekonečna a záložní cesty. V [úvodním běhu](results/medium-fixed-0.validated.json)
souhlasilo všech 960 přímých bitových porovnání včetně obou příznaků
a počtů. Tato dodatečná kontrola byla během čtyř úplných běhů vypnutá.
Ve všech čtyřech případech nastalo OPTIMAL po 172 925 iteracích a 744
refaktorizacích. Souhlasily bity cíle, otisk primárního řešení, všech
2 883 kontrolních bodů, monitor bez časů i certifikace původní úlohy.
Kandidát se použil ve všech párových přípravách svých dvou běhů.

Nezjistil jsem další průchod, kopii, trvale držené pole ani práci při
refaktorizaci. Zahřátá příprava měla v cílených testech nulové alokace.
Celý řešič alokoval kumulativně přibližně 342,65 až 342,66 GB v každém
běhu. Vykázaná kompilace během řešení trvala pod 0,015 s v každém běhu.

## Ověření uložených dat

[Souhrn obou párů](results/summary.json) obsahuje i časy všech úseků.
Z kořene pracovní kopie na commitu `1da7892a` lze ověřit výsledky,
vstup, otisky, nastavení, posloupnost běhů a přepočítat rozdíly.

```sh
python3 -B diagnostics/ft-paired-rhs-fixed-full/run.py --verify
```
