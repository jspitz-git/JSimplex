# Souvislé úseky v celém řešení medium.mps

Reference je prototyp přímého FT `0e1dec2c`. Kandidát používá
ověřené souvislé úseky nejméně osmi sloupců při dělení s výstupem
v párovém FTRANu. Uvnitř úseku se fyzický i výstupní index
posouvají o jednu. Kratší úseky používají původní smyčku.
Zůstávají původní kontroly diagonál, tolerance, pořadí substituce,
všechny čtyři výstupní a pracovní vektory i záložní cesty.

`medium.mps` při FT/240, CPU 2 ARM64, jedno vlákno Julie a jedno
vlákno BLAS, dual steepest edge a refaktorizace při první výstraze
monitoru BTRANu. Dva obrácené páry běžely postupně, každý běh
v samostatném procesu po zahřátí. Sloupec dělení s výstupem
zahrnuje odloženou část U. Výstup zbývající části je zvlášť.

| Pořadí běhů | Dělení s výstupem R → K (s) | Výstup zbytku R → K (s) | Údržba úseků (s) | Celá párová fáze U R → K (s) | Celé řešení R → K (s) |
|---|---:|---:|---:|---:|---:|
| Reference, kandidát | 100,57 → 83,82 (−16,65 %) | 22,61 → 22,91 (+1,33 %) | 2,722 | 549,67 → 533,51 (−2,94 %) | 3 924,10 → 3 875,59 (−1,24 %) |
| Kandidát, reference | 99,91 → 83,66 (−16,27 %) | 22,48 → 22,84 (+1,61 %) | 2,730 | 534,91 → 535,29 (+0,07 %) | 3 851,48 → 3 857,72 (+0,16 %) |

| Pár | Úspora dělení s výstupem po odečtení údržby (s) | Úplná sestavení / přírůstkové rotace | Špička bufferu (MiB) | Rozdíl alokovaných bajtů K − R |
|---|---:|---:|---:|---:|
| 1 | 14,02 | 803 / 171 714 | 3,998 | +9 567 256 |
| 2 | 13,53 | 802 / 171 715 | 3,998 | +9 585 784 |

Celá párová fáze U zahrnuje sestupnou substituci, výstup a vlastní
údržbu úseků po vyhodnocení způsobilosti pole. Záznam potvrzení
rotace vzniká při zveřejnění aktualizace. Jeho čas patří do
samostatné údržby úseků a celého řešení. Údržba přírůstkově
upravuje evidenci po potvrzené rotaci. Úplné sestavení projde
obě existující permutace jednou. Evidence přidává jeden buffer
úseků a odebírá dvě nepřímá čtení indexů za sloupec v přímé smyčce.
Zahřátí trvalo 25,75–26,12 s v oddělené části protokolu.

Čas dělení s výstupem klesl v obou párech o přibližně 16 s.
Po odečtení času výstupu a údržby z celé párové fáze U vychází
změna zbytku fáze na −2,20 s v prvním páru a +13,78 s v druhém.
Druhý pár tak přibližně spotřeboval úsporu dělení v jiné části
párové fáze. Samotné časované reference se v čase celého řešení
lišily o 72,61 s. Dopad na celé řešení je v tomto měření
neprůkazný.

## Numerické ověření

Kontrolní běhy do 960 pivotů použily původní nastavení a shodnou
trajektorii. U kandidáta proběhlo deset bitových porovnání obou
výstupů a obou pracovních vektorů proti původní substituci přímo
v živém řešiči. Všechny celé běhy skončily jako `OPTIMAL` a prošly
původní certifikací. Audit souhlasí v 172 925 iteracích,
744 refaktorizacích, 172 891 párových voláních, všech 2 883
bodech trajektorie, bitech cíle, otisku primárního řešení
a výsledcích monitoru BTRANu.

Po první referenci byl ve validátoru opraven předpoklad o délce
seznamu U v každém volání. Částečné seznamy se používají na
původní záložní cestě. Správný součet 59 381 488 012 návštěv
sloupců je součástí dříve ověřeného auditu. První reference
prošla po opravě s původními záznamy, otisky, solverem i naměřeným
časem. Její původní validátor je uložený vedle aktuálního.

[Souhrn měřených párů](results/summary.json) ·
[Předchozí přehrání na společných stavech](../ft-paired-upper-contiguous-screen/README.md)

Z kořene pracovní kopie lze ověřit uložené protokoly.

```sh
python3 -B diagnostics/ft-paired-upper-contiguous-full/run.py verify
```

