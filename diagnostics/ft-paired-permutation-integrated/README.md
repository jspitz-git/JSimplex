# Sloučená permutace a zápis spike v párovém FTRANu

Po přehrání historie FT načte [smyčka fused](reproduce/permutation.jl)
každou dvojici z pořadí L a zapíše ji do pořadí U. První složku současně
uloží do připraveného pole spike v logickém pořadí řádků.
Dosavadní SIMD redukce kontroluje konečnost, výskyt záporné nuly
a počet nenulových položek pro každou stranu zvlášť. Znaménka obou nul
se zachovávají. Příprava pravých stran nadále používá
[post_guard](../ft-paired-rhs-post-guard-integrated/README.md).

## Kontroly a záloha

[Zapojení do prototypu](reproduce/loader.jl) zachovává původní smyčku
i pořadí kontrol obou nepřímých indexů. Sloučení vyžaduje ARM64,
běžný proložený výpočet Float64, odpovídající vektory a mapy stejné
délky, kontrolu překryvů paměti a dosud nezveřejněný záznam spike.
Při nesplnění podmínek či při auditu adaptivního FTRANu se použije
původní postup.

Pro každou cílovou pozici se kontroluje, zda její inverzní mapa vede na
původní logický řádek. To vylučuje opakovaný zápis na stejné místo.
Při nesouladu se po dokončení permutace celý spike načte původní cestou.
Tím se i pro duplicitní cílový index zachová poslední zápis.
Neplatný index nadále vyvolá BoundsError. Finální ověření obou vektorů
před zveřejněním spike zůstává beze změny. Tolerance primární i duální
přípustnosti zůstaly 10⁻⁷ a nulová tolerance 10⁻¹².

## Práce a paměť

Při každém úspěšném sloučení odpadá druhý průchod všemi řádky včetně
opětovného čtení cílové mapy a první složky dvojic. Přibývá jedno čtení
existující inverzní mapy a porovnání na řádek. Při nesouladu map
se navíc zopakuje zápis spike. Kontrola kódu nezjistila zbytečný
průchod, novou kopii, další řešení s bází ani nové uložené pole.
Při aktualizaci a refaktorizaci nic nepřibývá.

[Samostatné měření](cost.jl) na 343 462 řádcích se dvěma částečnými
permutacemi použilo po zahřátí na ARM64 po 64 párech v každém pořadí.
[Průměry obou pořadí](results/cost.txt) jsou v µs za permutaci včetně
spike. Obě smyčky alokovaly 0 B. Kontroly shody proběhly mimo časování.

| Hustota každé strany | Původní výpočet | fused |
|---|---:|---:|
| 0,1 % | 826,27 | 451,48 |
| 100 % | 908,46 | 476,06 |

V [předchozích dvou obrácených párech](../ft-paired-permutation-full/README.md)
na celém medium.mps při FT/240 klesla průměrná doba permutace se spike
ze 133,09 na 75,53 s a celého párového FTRANu ze 615,33 na 561,29 s.
Celé řešení zlevnilo v jednotlivých párech o 8,49 a 54,20 s.
Rozptyl časů mimo párový FTRAN omezuje přesnost tohoto odhadu.

## Ověření

[Kontrola výpočetních definic](reproduce/compare-live.jl) porovnává
specializaci měřené varianty 5 bez osmic a bez časovačů včetně způsobilosti,
kontroly inverzní mapy, umístění i původní zálohy.
[Cílené testy](reproduce/fixtures.jl) provádějí přímo původní a změněný
úsek párového FTRANu. Ověřují výsledky bitově včetně spike, příznaků,
znamének nul, podnormálních hodnot, nekonečen, NaN, chybných indexů,
duplicit, rozměrů a záložních cest.

[Ověřovač měření](reproduce/measured.py) ověřuje původní zdroje, soubory,
vstup, příkazy, nastavení, oba páry i jejich průběh proti
[archivovanému manifestu](previous-prototype.json). Integrovaná verze
přebírá ověřený certifikát celého medium.mps. V novém běhu prvních
2 400 pivotů kontroluje každé párové volání před substitucí U proti
skalárnímu výpočtu. Tyto dodatečné kontroly jsou pouze ve vstupu pro
omezený běh. Položka `paired_permutation_fused` označuje instalaci podpory,
`paired_permutation_fused_checks` počet porovnání a
`paired_permutation_fused_prefix_uses` počet sloučených zápisů při nich.

[Záznam ověření](results/integration-verification.json) zahrnuje také
afiro, sc50a, runtime.mps při FT/240 a FT/640, běžný režim a monitor
korekcí BTRANu v pasivním režimu i s refaktorizací.

Z kořene pracovní kopie lze ověřit uložené audity a samostatně zopakovat
měření smyčky.

```sh
python3 -B diagnostics/ft-paired-permutation-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-paired-permutation-integrated/cost.jl
```
