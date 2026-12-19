# SIMD a společná kontrola indexu v párovém FTRANu na medium.mps při FT/240

Příprava obou pravých stran se zkrátila v obou párech, průměrně
ze 104,32 na 83,52 s (−19,94 %). Celé řešení trvalo v průměru
o 14,00 s méně (−0,37 %). Pro celkový čas se směr rozdílu mezi páry
obrátil a trvalé zrychlení z těchto čtyř běhů nelze potvrdit.

## Dva obrácené páry

Tabulka zachovává pořadí čtyř samostatných zahřátých procesů.
R označuje prototyp `4ee659c1` a K zkoušenou variantu `combined`.
Čas přípravy je součástí času celého řešení. Zbytek je jejich rozdíl.

| Běh | Příprava (s) | µs na pár | Zbytek (s) | Celkem (s) | Z toho GC (s) |
|---|---:|---:|---:|---:|---:|
| R1 | 103,091 | 596,28 | 3 624,390 | 3 727,481 | 142,748 |
| K1 | 84,939 | 491,29 | 3 659,083 | 3 744,022 | 142,420 |
| K2 | 82,098 | 474,85 | 3 644,852 | 3 726,949 | 145,520 |
| R2 | 105,542 | 610,45 | 3 665,952 | 3 771,493 | 146,107 |

| Rozdíl K − R | Příprava | Zbytek | Celkem |
|---|---:|---:|---:|
| 1 | −18,15 s (−17,61 %) | +34,69 s | +16,54 s (+0,44 %) |
| 2 | −23,44 s (−22,21 %) | −21,10 s | −44,54 s (−1,18 %) |
| Průměr | **−20,80 s (−19,94 %)** | +6,80 s | **−14,00 s (−0,37 %)** |

Rozdíly jsou spočítány z nezaokrouhlených časů, procenta v posledním
řádku z poměru průměrů. Kandidát zkrátil přípravu ve všech osmi
úsecích obou párů o 12,80 až 26,15 %. Prvních sedm úseků tvoří
po 24 000 voláních, poslední 4 891. Úseky téhož řešení nejsou
nezávislá opakování. Samotné reference se v celkovém čase lišily
o 44,01 s. Změnu času mimo přípravu nelze z těchto údajů připsat
konkrétní části řešiče.

## Rozsah a kontrola správnosti

Běhy proběhly postupně na jádře 2, ARM64, Julia 1.13.0 s -O1 -g0,
jedno vlákno Julie a BLAS. Zahřátí trvalo 26,04 až 27,90 s mimo čas
řešení. Kompilace během řešení zabrala v každém běhu méně než 0,015 s.
Nastavení zahrnuje duální steepest edge, FT/240, presolve, automatické
škálování a refaktorizaci při první výstraze monitoru BTRANu. Žádná
výstraha refaktorizaci nevyvolala. Tolerance zůstaly 10⁻⁷, 10⁻⁷ a 10⁻¹².

[Časovač](timing.jl) začíná po společné kontrole způsobilosti
proložených vektorů. Zahrnuje nové podmínky kandidáta, permutaci,
škálování, zápis dvojic, příznaky a počty nenulových hodnot před L.
Všechny běhy provedly 172 891 párových příprav se 343 462 řádky
a násobícím škálováním. Kandidát pokaždé použil [SIMD se společnou
kontrolou indexu](kernel.jl), stejný výpočet jako v [předchozím
experimentu](../ft-paired-rhs-next-screen/README.md).

Přístup do permutace zůstává kontrolovaný. Po ověření shodných
délek a typů vektorů chrání jedna kontrola každého indexu vůči škále
i obě čtení vstupů. SIMD vyhodnocuje obě složky odděleně a zachovává
rozlišení znaménkových nul, nekonečen a NaN. Při dělení a nesplnění
požadavků kandidáta se použije dosavadní příprava. Vnější kontroly,
původní záložní smyčka i ověření řešení zůstaly zachované.

[Cílené testy](fixtures.jl) prošly v běžném i auditním režimu,
včetně chyb indexů a délek, hustých a řídkých vstupů, výjimečných
hodnot a dělení. Zahřátá příprava nealokovala paměť. Při kontrole
jsem nenašel žádnou další kopii, průchod ani trvale držené pole
v kandidátovi. Celkem oba postupy zpracovaly každý v jednom běhu
59 381 488 642 dvojic hodnot. Celý řešič v každém běhu alokoval
kumulativně přibližně 342,65 GB.

Před časováním se na prvních 960 pivotech porovnaly všechny bity
obou vstupních vektorů po přípravě, počty i příznaky proti současnému
prototypu. Tato dodatečná kontrola byla během čtyř úplných běhů vypnutá.
Všechny dosáhly OPTIMAL po 172 925 iteracích a 744 refaktorizacích
a prošly závěrečnou certifikací původní úlohy. Shodují se bity cíle,
otisk primárního řešení, monitor po vynechání časů a všech 2 883
uložených kontrolních bodů průběhu.

## Ověření uložených podkladů

Z kořene pracovní kopie na commitu `4ee659c1` lze ověřit [souhrn
a časy úseků](results/summary.json), zdroje, nastavení, výsledky
a průběh bez opakování výpočtů. Vyžaduje se také původní soubor
[ze srovnání variant](../ft-paired-rhs-next-screen/kernel.jl).
[Protokol běhů](results/queue.log) obsahuje pořadí a stav ověření.

```sh
python3 -B diagnostics/ft-paired-rhs-simd-full/run.py --verify
```
