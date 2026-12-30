# Samostatný FTRAN se sloučeným dělením a výstupní permutací

[Zapojení](reproduce/loader.jl) mění závěr samostatného FTRANu s fyzickým
pořadím řádků. [Výpočet](reproduce/fusion.jl) používá stejné pole diagonál
jako [předchozí prototyp](../ft-single-diagonal-integrated/README.md).
Příprava pravé strany, L, historie, uložení spike, párový FTRAN, BTRAN
a aktualizace FT se nemění. Instalaci potvrzuje `single_upper_output_fusion`.

## Výpočet a záložní cesty

Konec U včetně všech odečítání zpracuje původní smyčka. V ověřeném
začátku U má každý sloupec jen diagonálu. Každý podíl se ve stejném
sestupném pořadí uloží do pracovního vektoru a rovnou do příslušné
výstupní pozice. Tyto zápisy jsou nezávislé díky permutaci sloupců.
Závěrečný samostatný výstupní průchod stačí jen pro konec U.

- Původní kontroly dostupnosti pole ověřují typ Float64, prostředí,
  vlastníka, pořadí, stáří a platnost, bezpečnost a úplnost aktivního
  seznamu i rozměry a nepřekrývání paměti. Při neúspěchu, auditu
  adaptivního FTRANu nebo počítání práce se použije původní substituce
  s odděleným výstupem. Zůstává i uložená záložní metoda.
- Sloučení navíc vyžaduje samostatný výstupní vektor Float64 správné
  velikosti. Překryv s pracovním vektorem nebo diagonálami přepíná na
  předchozí výpočet s odděleným výstupem.
- Nulová nebo nekonečná diagonála či NaN vrátí dosud nezpracované
  sloupce původní smyčce. Poté se celý výstup zapíše v původním pořadí.
  Žádná eliminace ani dělení se neopakuje. Primární a duální tolerance
  zůstávají 10⁻⁷ a nulová 10⁻¹².

## Výkon a paměť

[Dva obrácené páry na celém medium.mps](../ft-single-output-fusion-full/README.md)
při FT/240 mají v každém běhu 38 853 vhodných a 6 278 záložních volání.
Při vhodných voláních klesl celkový čas U s výstupem o 6,49 a 12,84 s.
Včetně zálohy klesl průměrný čas U s výstupem ze 125,77 na 119,53 s
a samostatného FTRANu z 220,05 na 217,59 s. Celé řešení bylo v prvním
páru delší o 24,59 s a ve druhém kratší o 106,58 s. Rozptyl mimo
samostatný FTRAN brání spolehlivému odhadu celkové úspory.
[Při opakování na stejných stavech](../ft-single-output-fusion-replay/README.md)
zlevnila U s výstupem o 4,76 % a samostatný FTRAN o 3,58 %.

Kontrola kódu nezjistila zbytečný nový průchod, kopii, řešení s bází
ani trvale držené pole. Ověření výstupu má konstantní cenu na volání.
U ověřeného začátku odpadla druhá čtení fyzického indexu a podílu.
Při refaktorizaci ani aktualizaci FT nepřibývá práce. Ověřovací kopie,
kontrola permutace a nezávislý výpočet patří pouze do auditu prefixu.

[Samostatný test](cost.jl) používá 343 462 sloupců, z toho 278 784
s jedinou položkou v počátečním úseku, zjednodušený konec U a náhodnou
výstupní permutaci. [Časy po zahřátí](results/cost.txt) v µs jsou
průměry z 32 dvojic v každém pořadí na ARM64. Obnova vstupu a bitové
porovnání obou vektorů jsou mimo měřený úsek. Obě varianty po zahřátí
alokovaly 0 B na volání.

| Vstup | U s výstupem před integrací | U s výstupem po integraci |
|---|---:|---:|
| Řídký, přibližně 0,1 % nenul | 1 383,35 | 1 165,70 |
| Hustý | 1 399,51 | 1 241,58 |
| Řídký, neplatné pole | 3 729,49 | 3 731,74 |

## Ověření

[Kontrola definic](reproduce/compare-live.jl) ověřuje shodu jádra se
změřenou variantou, umístění výpočtu a zachování zálohy po odstranění
časovačů a čítačů. [Cílené testy](reproduce/fixtures.jl) s kontrolou mezí
ověřují permutace, obě znaménka nuly, subnormální a neplatné hodnoty,
překryvy, vlastnictví, stáří a neplatné diagonály. Prošlo 1 570 kontrol
v běžném režimu a po 1 571 při auditu a počítání práce.

[Na prvních 2 400 pivotech medium.mps](results/medium-prefix.toml) při
FT/240 se u všech 47 samostatných substitucí U shodovaly po jednotlivých
bitech pracovní vektor i permutovaný výstup s původním výpočtem. Pole bylo
použitelné 34krát, ve 13 případech se ověřila záloha. Počty uvádějí
`single_upper_checks` a `single_upper_prefix_uses` pouze v tomto auditu.
Prošla i původní ověření párového FTRANu včetně 25 porovnání po U.

[Doklady o integraci](results/integration-verification.json) zahrnují
devět nových běhů, včetně afiro, sc50a, runtime.mps při FT/240 a FT/640,
obou režimů monitoru a samostatného ověření vstupu pro medium.mps.
Výsledky, kontroly a počty odpovídají předchozímu prototypu.
Při importu byly hlášeny výstrahy OpenSpecFun_jll a Bzip2_jll a v původním
trasování upozornění na rozsah platnosti proměnné `ex`.

[Ověření měřených běhů](reproduce/measured.py) čte [archivovaný
manifest](previous-prototype.json) a kontroluje původní nastavení a otisky
po překladu cest. Všechny čtyři běhy na celém medium.mps měly shodné
otisky pivotů a primárního řešení, bity cíle, 172 925 iterací, 744
refaktorizací a 2 883 kontrolních bodů. Po ověření definic, podkladů
a nastavení přebírá integrovaná verze [certifikát druhého běhu
kandidáta](../ft-single-output-fusion-full/results/fuse-2.toml).

Ověření z kořene experimentální pracovní kopie

```sh
python3 -B diagnostics/ft-single-output-fusion-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-single-output-fusion-integrated/cost.jl
```
