# Adaptivní výstup párové substituce U při FT/240

Experiment vychází z přímého FT `0e1dec2c`. [Přepínač](adaptive.jl)
vyhodnocuje posledních 16 párových volání včetně aktuálního. Prvních
15 volání používá původní smyčku. Po zaplnění okna se úseky zapnou při
součtu alespoň 65 536 sloupců a vypnou při součtu pod 32 768 sloupců.
Do okna se zapisuje délka ověřené oblasti odloženého dělení. Pokud se
dělení neodkládá, zapíše se nula. Nevyžaduje to nový průchod sloupci.

[Řízení evidence](controller.jl) zachová okno i přes refaktorizaci.
Zahřátí do okna měřeného běhu nevstupuje. Při vypnutí se zneplatní
evidence i potvrzení rotace. Vypnutá větev je neudržuje. Při dalším
použití se evidence obnoví z obou aktuálních permutací. Původní kontroly
vlastnictví, stáří a rotace zůstávají aktivní. V úsecích kratších než
osm sloupců proběhne původní smyčka. Prototyp je určen pro jediný
souběžně řešený model v procesu, stejně jako stávající cache diagonál.

## Výsledek

Přepínač na `medium.mps` pokryl 99,99 % odložených dělení a v obou
bězích se šestkrát zapnul a pětkrát vypnul. Po odečtení údržby
evidence se dělení s výstupem zkrátilo o 15,98 a 15,13 s. Celá párová
fáze U včetně přepínače se zkrátila o 7,16 a 20,47 s. Celé řešení
ušetřilo 1,95 a 45,49 s. Rozptyl je velký vůči úspoře měřené části.
Oba běhy použily stejný počet sloupců v zapnutém režimu, počet úplných
sestavení se mírně lišil. Počet přechodů není příčinou stovek obnov.

Na `net12` činila úspora dělení po odečtení údržby 19,94 a 12,03 ms.
Na `runtime` to bylo 2,93 a 2,05 ms a na `bab5` 1,12 a 1,21 ms.
U těchto úloh se směr změny celkového času mezi páry obrátil.
Na `air04` nevznikla žádná evidence úseků, takže rozdíl celkových
časů na této úloze nelze přičíst rychlejšímu výstupu po úsecích.
Původní [varianta s trvale povolenými úseky](../ft-paired-upper-contiguous-models/README.md)
na `air04` prováděla 135 úplných sestavení. Její historické časy
nejsou součástí tohoto porovnání.

## Měření

Každá úloha má dva obrácené páry. V prvním běžela reference a poté
adaptivní varianta, ve druhém naopak. Tabulky vždy uvádějí referenci
vlevo. Záporné změny času znamenají zrychlení. Všechny běhy jsou
samostatné procesy, postupně na jádře 2 ARM64, s jedním vláknem Julie
a BLAS. Nastavení zahrnuje duální steepest edge, presolve, automatické
škálování a refaktorizaci při první výstraze BTRANu. Úlohy MIPLib jsou
spojité relaxace. Primární i duální tolerance zůstaly 10⁻⁷,
nulová tolerance 10⁻¹².

| Model | Pár | Dělení s výstupem (ms) | Údržba (ms) | Párová fáze U včetně údržby (s) | Celé řešení (s) | Změna řešení |
|---|---:|---:|---:|---:|---:|---:|
| runtime | 1 | 23,971 → 20,187 | 0,852 | 3,8776 → 3,6756 | 83,840 → 83,260 | −0,69 % |
| runtime | 2 | 23,763 → 20,887 | 0,824 | 3,6760 → 3,7032 | 82,922 → 83,970 | +1,26 % |
| net12 | 1 | 150,082 → 124,641 | 5,506 | 0,3397 → 0,3170 | 4,303 → 4,222 | −1,87 % |
| net12 | 2 | 143,935 → 126,428 | 5,474 | 0,3284 → 0,3169 | 4,242 → 4,282 | +0,95 % |
| bab5 | 1 | 6,961 → 5,537 | 0,305 | 0,6225 → 0,6142 | 9,776 → 9,865 | +0,90 % |
| bab5 | 2 | 7,130 → 5,598 | 0,320 | 0,6300 → 0,6177 | 9,951 → 9,907 | −0,45 % |
| air04 | 1 | 1,392 → 1,394 | 0,000 | 0,1074 → 0,0992 | 1,870 → 1,810 | −3,20 % |
| air04 | 2 | 1,381 → 1,386 | 0,000 | 0,0977 → 0,0982 | 1,771 → 1,751 | −1,13 % |
| medium | 1 | 100 797,511 → 82 110,259 | 2 712,008 | 551,6669 → 544,5087 | 3 899,942 → 3 897,989 | −0,05 % |
| medium | 2 | 100 291,765 → 82 548,357 | 2 618,265 | 557,4445 → 536,9730 | 3 905,197 → 3 859,709 | −1,16 % |

Údržba zahrnuje záznam potvrzených rotací a vlastní údržbu evidence.
Čas rozhodování přepínače je zahrnut v párové fázi U i v celém řešení.
Samostatné časovače pro rozhodování při každém volání by přidaly další
režii. Čas společné přípravy pole diagonál je mimo uvedenou fázi U.
Dělení s výstupem zahrnuje celý ověřený začátek U i při vypnutých úsecích.

| Model | Pár | Iterace | Refaktorizace | Zapnutí / vypnutí | Volání s evidencí / párová celkem | Podíl odložených sloupců při zapnutí | Sestavení / rotace | Špička pole úseků (KiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| runtime | 1 | 30 440 | 131 | 2 / 2 | 532 / 17 216 | 96,53 % | 3 / 529 | 72,1 |
| runtime | 2 | 30 440 | 131 | 2 / 2 | 532 / 17 216 | 96,53 % | 3 / 529 | 72,1 |
| net12 | 1 | 5 287 | 22 | 1 / 0 | 5 272 / 5 287 | 99,69 % | 24 / 5 248 | 153,1 |
| net12 | 2 | 5 287 | 22 | 1 / 0 | 5 272 / 5 287 | 99,69 % | 24 / 5 248 | 153,1 |
| bab5 | 1 | 17 062 | 72 | 1 / 1 | 715 / 17 062 | 97,85 % | 5 / 710 | 32,1 |
| bab5 | 2 | 17 062 | 72 | 1 / 1 | 715 / 17 062 | 97,85 % | 5 / 710 | 32,1 |
| air04 | 1 | 4 493 | 19 | 0 / 0 | 0 / 4 487 | 0,00 % | 0 / 0 | 0,0 |
| air04 | 2 | 4 493 | 19 | 0 / 0 | 0 / 4 487 | 0,00 % | 0 / 0 | 0,0 |
| medium | 1 | 172 925 | 744 | 6 / 5 | 172 502 / 172 891 | 99,99 % | 800 / 171 702 | 4 093,5 |
| medium | 2 | 172 925 | 744 | 6 / 5 | 172 502 / 172 891 | 99,99 % | 797 / 171 705 | 4 093,5 |

Podíl sloupců popisuje, kolik odložených dělení připadá na zapnutý režim.
Zahrnuje i krátké úseky s původním indexováním. Okno přidává 128 bajtů
dat vedle několika skalárů. Jeho aktualizace pracuje v konstantním čase
bez alokace. Kapacita pole úseků se ponechává pro další použití.
Úplná obnova jednou prochází obě permutace, rotace může vyžadovat
průchod a posun části pole úseků. V měřeném řešiči nepřibylo řešení
s bází ani kopírování pracovních vektorů.

| Model | Pár | Rozdíl alokovaných bajtů | Zahřátí mimo měření (s) | Kompilace v měření (s) | Vzorky trajektorie |
|---|---:|---:|---:|---:|---:|
| runtime | 1 | 159 256 | 28,125 → 28,395 | 0,014 → 0,014 | 508 |
| runtime | 2 | 796 776 | 28,327 → 28,833 | 0,014 → 0,014 | 508 |
| net12 | 1 | 228 672 | 18,078 → 18,629 | 0,010 → 0,011 | 89 |
| net12 | 2 | 238 480 | 18,504 → 18,063 | 0,011 → 0,012 | 89 |
| bab5 | 1 | 40 488 | 18,912 → 18,092 | 0,011 → 0,011 | 285 |
| bab5 | 2 | 34 360 | 18,264 → 18,362 | 0,012 → 0,012 | 285 |
| air04 | 1 | −2 000 | 18,325 → 18,265 | 0,012 → 0,013 | 76 |
| air04 | 2 | −80 | 18,350 → 18,373 | 0,011 → 0,011 | 76 |
| medium | 1 | 9 464 728 | 25,611 → 26,316 | 0,013 → 0,014 | 2 883 |
| medium | 2 | 9 651 256 | 26,100 → 26,012 | 0,014 → 0,010 | 2 883 |

Rozdíl alokovaných bajtů platí pro celé řešení ve směru kandidát minus
reference. Samotné přepínání podle testu nealokuje. Při kontrole jsem
nenašel zbytečné průchody sloupci nebo kopie vektorů přidané přepínačem.
Kapacita pole úseků zůstává na velké úloze téměř 4 MiB.

## Ověření

[Měřicí skript](run.py) kontroluje zdroje, otisky vstupů, nastavení,
původní certifikaci, stav OPTIMAL, bity cíle, otisk primárního řešení,
iterace, refaktorizace, výsledky monitoru, počty volání a návštěv sloupců
a bajtovou shodu vzorkovaných trajektorií vůči uložené referenci.
Pro časové srovnání používá výhradně nová měření. Parametr `medium`
volí společnou cestu s monitorem. Konkrétní model určuje `FT_MODEL_PATH`.
Samostatný kontrolní běh net12 porovnal 55 vzorků obou výstupních
a obou pracovních vektorů bitově. Do časů se nezapočítává.

Všech 20 běhů prošlo certifikací a porovnáním. Uspělo 10 059 kontrol
adaptivní varianty a 8 025 kontrol správy úseků. V samostatné
[obecné sadě JSimplexu](package-tests.md) nad nezměněným kódem bez
experimentu selhalo 256 kontrol. [Úplný protokol](results/package-tests.log)
obsahuje i podrobnosti jednotlivých selhání.

Z kořene experimentální kopie lze ověřit [souhrn](results/summary.json)
a uložené protokoly následujícím příkazem.

```sh
python3 -B diagnostics/ft-paired-upper-adaptive-spans/run.py verify
```
