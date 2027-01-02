# Kontrola čtyř diagonál v samostatném FTRANu

[Varianta block4](reproduce/block4.jl) navazuje na
[span16x4](../ft-single-upper-tail-integrated/README.md). [Zapojení](reproduce/loader.jl)
mění jen zpracování souvislých úseků v ověřeném začátku U při samostatném
FTRANu. Instalaci potvrzuje `single_upper_block4`. Příprava pravé strany,
L, historie, spike, párový FTRAN, BTRAN i aktualizace FT se nemění.

## Výpočet a záložní cesty

- V koncové části U zůstává stejná substituce včetně přednačtení indexů
  a hodnot o 16 sloupců na ARM64. V počátečních sloupcích s jedinou
  položkou zůstává dělení spojené s výstupní permutací. Při nedostupnosti
  úseků nebo pro části kratší než osm položek zůstává původní indexování.
- V delších úsecích se po ověření rozsahu kontrolují vždy čtyři diagonály
  před prvním dělením. Absolutní hodnota Float64 musí mít bitovou
  reprezentaci v rozsahu od 1 do `0x7fefffffffffffff` včetně. Odečtení
  jedničky v UInt64 převede obě znaménka nuly mimo platný rozsah.
  Projdou i nejmenší nenulové subnormální hodnoty. Dělení i zápisy do
  pracovního vektoru a výstupu zachovávají sestupné pořadí.
- Při neplatné čtveřici se od nejvyššího indexu této čtveřice pokračuje
  jednotlivě. První nulová nebo nekonečná diagonála či NaN předá zbývající
  sloupce původní smyčce. Potom se zapíše celý výstup. Žádné dělení ani
  eliminace se neopakují. Zbytky po čtveřicích se zpracují jednotlivě.
- Zůstávají kontroly typu a prostředí, vlastníka, pořadí, stáří a platnosti
  pole diagonál, aktivního seznamu, rozměrů a překryvů. Audit adaptivního
  FTRANu, počítání práce a nevyhovující vstupy používají původní záložní
  cesty. Primární a duální tolerance zůstávají 10⁻⁷ a nulová 10⁻¹².

## Výkon a paměť

[Dva obrácené páry na celém medium.mps](../ft-single-upper-block-full/README.md)
při FT/240 porovnaly měřenou variantu s předchozím prototypem. Časy
a rozdíly jsou v sekundách. Záporná změna znamená úsporu.

| Operace | Průměr před | Průměr po | Změna v 1. páru | Změna ve 2. páru |
|---|---:|---:|---:|---:|
| U s výstupem | 105,27 | 100,08 | −5,16 | −5,21 |
| Samostatný FTRAN | 201,31 | 197,52 | −6,00 | −1,59 |
| Celé řešení | 3 578,65 | 3 542,70 | −53,71 | −18,19 |

U s výstupem zlevnila o 4,93 % a samostatný FTRAN o 1,88 %.
V každém běhu bylo 38 852 volání s úseky, jedno s původním indexováním
začátku U a 6 278 záložních volání. Z průměrné úspory celého řešení
35,95 s připadá 32,16 s na části mimo samostatný FTRAN. Celou úsporu
nelze spolehlivě připsat změně v U. [Při přehrání na 706 stejných stavech
a pravých stranách](../ft-single-upper-block-screen/README.md) klesl čas
U s výstupem o 5,02 % a samostatného FTRANu o 3,30 %.

Kontrola kódu nezjistila zbytečný průchod vektorem, kopii, další řešení
s bází ani nové trvale držené pole. Přibývá jedna kontrola rozsahu
na vhodný úsek a nejvýše čtyři opakované kontroly při neplatné diagonále.
Při refaktorizaci ani při aktualizaci FT nepřibývá údržba.

[Samostatný test](cost.jl) na 343 462 sloupcích používá 278 784 počátečních
sloupců s jedinou položkou, zjednodušený konec U a cyklický posun výstupní
permutace o 4 096 pozic. [Časy po zahřátí](results/cost.txt) v µs jsou
průměry z 32 dvojic v každém pořadí na ARM64. Obnova vstupu a bitové
porovnání obou vektorů jsou mimo měřený úsek.
Obě verze po zahřátí alokovaly 0 B na volání.

| Vstup | U s výstupem před integrací | U s výstupem po integraci |
|---|---:|---:|
| Řídký, přibližně 0,1 % nenul | 957,23 | 799,19 |
| Hustý | 948,81 | 831,90 |
| Řídký, neplatné pole | 3 762,49 | 3 763,40 |
| Hustý, neplatné pole | 3 863,13 | 3 824,08 |

## Ověření

[Kontrola definic](reproduce/compare-live.jl) vybere z měřeného kódu
variantu `Val(2)` a vyhodnotí pevné přepínače. Ověřuje shodu výpočetních
definic i místa volání po odstranění měřicích čítačů a časovačů.
Kontroluje také zachování uložené záložní metody.

[Cílené testy s kontrolou mezí](reproduce/fixtures.jl) zahrnují krátké
a dlouhé úseky, permutace, obě znaménka nuly, subnormální a neplatné
hodnoty, překryvy, nesprávné vlastníky, stáří a opakované cílové indexy.
Ověřují také shodu bitového testu s původním predikátem a každý možný
bod návratu do původní smyčky v testovaných úsecích. Prošlo 21 038
kontrol v běžném režimu a po 21 039 při auditu a počítání práce.

[Na prvních 2 400 pivotech medium.mps](results/medium-prefix.toml) při
FT/240 se u všech 47 samostatných substitucí U shodovaly po jednotlivých
bitech pracovní vektor i permutovaný výstup s původním výpočtem.
Pole diagonál i úseky byly použitelné 34krát, ve 13 případech se ověřila
záloha. Audit před použitím úseků porovnal každý úsek s oběma permutacemi.
Počty uvádějí `single_upper_checks`, `single_upper_prefix_uses`
a `single_upper_span_uses` pouze v tomto auditu. Prošla i původní
ověření párového FTRANu včetně 25 porovnání po U.

[Předchozí diagnostika](../ft-single-upper-tail-integrated/README.md)
zachytila zánik slabých odkazů na pořadí řádků během nezávislého
kontrolního výpočtu. Jen při tomto auditu proto `GC.@preserve` drží
již dostupné objekty pořadí od vstupu do kontroly po porovnání výsledků.
Zaniklé odkazy se neobnovují. Kontroly vlastnictví a stáří zůstávají
aktivní. Běžné řešení tyto objekty navíc nedrží.

[Doklady o integraci](results/integration-verification.json) obsahují
devět nových běhů. Patří mezi ně afiro, sc50a, runtime.mps při FT/240
a FT/640, oba režimy monitoru, samostatné ověření vstupního skriptu pro
medium.mps na runtime.mps a prefix medium.mps. Výsledky odpovídají
předchozímu prototypu. Při importu byly hlášeny výstrahy OpenSpecFun_jll
a Bzip2_jll a v původním trasování upozornění na rozsah platnosti
proměnné `ex`.

[Ověření měřených běhů](reproduce/measured.py) čte [archivovaný
manifest](previous-prototype.json) a kontroluje původní nastavení a otisky
po překladu cest. Všechny čtyři běhy na celém medium.mps měly shodné
otisky pivotů a primárního řešení, bity cíle, 172 925 iterací, 744
refaktorizací a 2 883 kontrolních bodů. Po ověření definic, podkladů
a nastavení přebírá integrovaná verze [certifikát druhého běhu
kandidáta](../ft-single-upper-block-full/results/block4-2.toml).

Ověření z kořene experimentální pracovní kopie

```sh
python3 -B diagnostics/ft-single-upper-block-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-single-upper-block-integrated/cost.jl
```
