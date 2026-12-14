# Odložení dělení v párové substituci U

Pokus vychází z přímého FT `35f1e0c5` při FT/240 na `medium.mps`.
Všechny zkoušky běžely na jádře 2 ARM64 s jedním vláknem Julie
a jedním vláknem BLAS. Vzorkovaly 49 stavů z prvních 12 000 pivotů.
Samotné přehrání používá stejné faktory a pravé strany a měří šest
opakování v každém z dvojice obrácených pořadí.

## Údržba počátečního úseku

Sestupná substituce nejprve provede všechny sloupce za ověřeným
počátečním úsekem jednopoložkových sloupců. Po tomto průchodu může
dělení odložených hodnot provést přímo výstupní permutace. Výstupní
a pracovní vektory dostanou původní hodnoty. Uložený vstupní spike
se zachytí stejně jako v referenci před substitucí. Při chybějícím
ověření pole nebo v průběžném auditním režimu se použije původní
substituce a její kontrola.

Při plném sestavení se hranice stanoví ve stávajícím průchodu polem.
Zkracování hranice jen podle prvního dotčeného sloupce pokrylo
16,1 % návštěv sloupců. Na vzorkovaných stavech prodloužilo
substituci společně s výstupem o 8,61 % a 8,60 %.

Druhá varianta používá potvrzení existující aktualizace FT. Při
rotaci bez výměn řádků se shodně posunou sloupce a jejich fyzické
diagonální řádky. Pokud z úseku odchází sloupec, sníží se hranice
o jednu pozici. Při změně ověřené položky na neověřenou se hranice
zpřísní v původním průchodu dotčenými hodnotami. Výměna řádků
nebo ztráta potvrzení vede ke konzervativnímu zkrácení. Za známou
hranicí lze při přírůstkové obnově ověřit nejvýše 64 dalších
položek ze stávajícího pole.

Tato údržba pokryla 66,1 % všech návštěv. Úsek se po kontrole
rotace zachoval v 9 544 obnovách a konzervativní zkrácení se
použilo ve 2 395 obnovách. Rozšíření vyžadovalo v průměru
27,6 čtení položky na přírůstkovou obnovu. Kandidát uchovává
hranici jako jedno celé číslo a využívá existující pole.

| Varianta | Reference → kandidát (ms) | Kandidát → reference (ms, R → K) |
|---|---:|---:|
| Sloučená substituce a výstup s průběžnou hranicí | 0,977 → 0,919 (−5,87 %) | 0,983 → 0,913 (−7,16 %) |
| Plné sestavení pole s výpočtem hranice | 2,583 → 2,559 (−0,93 %) | 2,623 → 2,520 (−3,94 %) |

Při plném sestavení byl medián změny podle pořadí −0,55 %
a +0,15 %. Měření ukazuje cenu stávajícího průchodu s přidanou
kontrolou hranice a rozptyl mezi stavy. Běžná přírůstková práce
se měří počtem navštívených položek. Časy celého řešení nejsou
součástí tohoto srovnání.

## Přesně nulové dvojice

U 11 200 144 z 11 260 053 odložených dvojic byl po zpracování zbytku U
pravý vstup v obou složkách přesně nulový. Další kandidát v tomto
případě spočítá pouze znaménka nul ze znamének vstupů a diagonály.
Zbývající hodnoty dělí původním způsobem.

Proti už sloučené variantě prodloužila tato větev měřenou operaci
o 2,15 % v pořadí sloučení → nuly a o 0,41 % v obráceném pořadí.
Samotné sloučení v této sérii zrychlilo o 7,14 % a 8,37 % vůči
původní substituci s výstupem. Výsledky zachovaly znaménkové nuly
a prošly 800 samostatnými aritmetickými případy.

## Numerické ověření

Při přehrání souhlasily bitově oba výstupy i oba pracovní vektory.
Živé běhy zopakovaly všech 200 bodů trajektorie a 50 refaktorizací
do pivotu 12 000. Původní nastavení a kontroly zůstaly zachované.

[Prosté zkracování úseku](../ft-paired-upper-boundary-screen/results/medium-screen.summary.json)
· [Průběžná údržba podle rotace](results/medium-screen.summary.json)
· [Přesně nulové dvojice](../ft-paired-upper-zero-pairs-screen/results/medium-screen.summary.json)
