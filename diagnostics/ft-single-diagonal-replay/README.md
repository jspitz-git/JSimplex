# Samostatný FTRAN s existujícím polem diagonál U

Na medium.mps při FT/240 klesl čas substituce U v průměru o **42,52 %**
a čas samostatného FTRANu o **29,40 %**. Výsledky pocházejí ze zahřátých
opakování na stejných stavech a pravých stranách. Doporučuji kandidáta
ověřit ve dvojicích celých řešení.

## Výsledky

Vážené průměry v ms na volání. Měření U zahrnuje ověření připravenosti
pole a výpočet v pracovním vektoru. Výstupní permutace je v čase FTRANu.

| Stav | Počet | Operace | Reference | Kandidát | Změna |
|---|---:|---|---:|---:|---:|
| Všechny | 706 | U | 3,684 | 2,118 | −42,52 % |
| Všechny | 706 | FTRAN | 5,246 | 3,704 | −29,40 % |
| Platné pole | 605 | U | 3,268 | 1,435 | −56,10 % |
| Platné pole | 605 | FTRAN | 4,609 | 2,804 | −39,16 % |
| Záložní cesta | 101 | U | 6,199 | 6,244 | +0,73 % |
| Záložní cesta | 101 | FTRAN | 9,094 | 9,136 | +0,46 % |

Rozdíly v µs na volání, kandidát minus reference. A je reference, B kandidát.
Vítězství vyžaduje nižší průměr na stavu přes všechna čtyři opakování.

| Operace | Pořadí AB | Pořadí BA | Průměr | 95% interval rozdílu | Vítězství |
|---|---:|---:|---:|---:|---:|
| U | −1 575,1 | −1 557,9 | −1 566,5 | −1 653,9 až −1 467,6 | 654/706 |
| FTRAN | −1 552,4 | −1 532,9 | −1 542,6 | −1 628,9 až −1 446,1 | 656/706 |
| FTRAN mimo U | +22,7 | +25,0 | +23,9 | +18,7 až +29,0 | 200/706 |

S platným polem vyhrál kandidát ve všech 605 stavech v obou měřených
časech. V jednotlivých čtvrtinách stáří historie (0–59 až 180–239)
klesl čas FTRANu s platným polem o 38,77 až 39,66 %. Všechna tato
volání měla povolený řídký průchod. Při záložní cestě zahrnoval interval
nulu pro U (−20,2 až +134,8 µs) i FTRAN (−21,5 až +131,4 µs). Do této
skupiny patří všech 86 stavů v původním rozměru.

Přepočet průměrného rozdílu na 45 131 volání dává přibližně **69,6 s**
úspory. Zrychlení celého řešení je třeba změřit samostatně. Výběr stavů,
již připravené seznamy, chování paměti po opakování a časování v jediném
procesu omezují přenositelnost výsledku. V 97 případech živý výpočet
nejprve obnovil seznam U. Opakování obou variant začínala s již obnoveným
seznamem. Časy celého FTRANu tudíž neobsahují jednorázovou cenu obnovy
ani prvotní přípravy dat po refaktorizaci. Nelze je přímo porovnávat
s [profilem živého výpočtu](../ft-forward-reuse8-profile/README.md).

## Kandidát a kontroly

[Kandidát](kernel.jl) před použitím vyžaduje správný faktor, U, pořadí,
stáří, platný úplný seznam sloupců, bezpečný a neprázdný začátek,
odpovídající délky, běžné prostředí Float64 a oddělené pracovní pole.
Při auditu adaptivního FTRANu, měření práce či nesplnění podmínek
použije původní volání. Koncové sloupce řeší původní smyčkou nad pohledem.
Poté dělí v původním zpětném pořadí jen u ověřených jednopoložkových
sloupců. Při nulové či nekonečné hodnotě nebo NaN se zbývající část
zpracuje původní smyčkou. Dělení, pořadí odčítání, kontroly a tolerance
zůstávají zachovány. Výstupní permutace a práce se spike se nemění.

Nenašel jsem nový průchod vektorem, kopii, další řešení s bází ani nové
trvalé pole v kandidátovi. Přibývá kontrola platnosti na volání a kontrola
hodnoty každé využité diagonály. Odpadá čtení jednotlivých sloupců
v ověřeném začátku. Kandidát pole nesestavuje ani nemění. Kontrola
alokací po zahřátí na prvním vhodném vzorku naměřila v U u obou variant
0 B. Kopie, kontrolní průchody a opakování patří jen k diagnostice.

V živém průchodu bylo pole použitelné při 38 853 z 45 131 volání (86,09 %),
celkem pro 10 831 604 675 počátečních sloupců. Zbylých 6 278 volání
neprošlo první uvedenou podmínkou v počítadle důvodů u neplatného pole
(103), jiného stáří (6 153) nebo odlišného vlastníka (22).

## Postup a ověření

- Výchozí prototyp reuse8 na d8ad57f2. Ověřeny [uložené audity](reference.log),
  otisky zdrojů, podkladů, vstupu a nastavení. Julia 1.13.0 ARM64, jádro 2,
  jedno vlákno Julie i BLAS, dual steepest edge, FT/240 s refaktorizací při
  první výstraze BTRANu, presolve, automatické škálování, tolerance
  primární a duální 10⁻⁷, nulová 10⁻¹².
- [Cílené testy](fixtures.log) se zapnutou kontrolou mezí prošly v 1 080
  případech. Zahrnují řídká i hustá data, záporné nuly, subnormální čísla,
  neplatné údaje i záložní průchod. Zkouška 960 iterací ověřila 451 přehrání.
- V předběžných zkouškách se změnila dostupnost pole. [Oddělený pokus](weak.log)
  ukazuje, že slabý odkaz na neměnný objekt pořadí může po GC zaniknout.
  Příčina prvního rozdílu nebyla jednoznačně zachycena. Při konečném měření
  se GC pozastavila od zachycení vybraného vstupu do dokončení přehrání.
  Platnost pole se kontroluje při každém použití. V konečném běhu se počet
  platných polí i délky v součtu shodovaly s předchozím profilem.
- [Přehrávání](replay.jl) vybírá s pevným semenem jedno volání z každé
  skupiny 64 po sobě jdoucích volání, z poslední skupiny 11 volání také jedno.
  Každé reprezentuje velikost své skupiny. Před časováním se nezávisle
  zkontrolovaly sloupce a diagonály. Následovalo
  zahřátí obou variant s kontrolou vstupů a čtyři dvojice v pořadí
  ABBA BAAB nebo BAAB ABBA. Celkem 2 824 časů na variantu. Každé volání
  začíná se stejným faktorem, pravou stranou a volbou slotu pro spike.
  Závěrečné přehrání reference ponechalo řešiči původní výsledek.
  Všech 7 766 přehrání včetně zahřátí a obnovení se bitově shodovalo ve
  výstupu, pracovním vektoru a při přípravě spike také ve spike a směru.
  Intervaly jsou z 3 000 bootstrapových výběrů bloků čtyř sousedních
  vzorků. Nevyjadřují rozptyl mezi procesy.
- Živá reference s diagnostikou doběhla do OPTIMAL po 172 925 iteracích
  a 744 refaktorizacích. Shodují se otisky pivotů, cíle, primárního řešení,
  všech 2 883 kontrolních bodů, monitor a závěrečná certifikace. Čas
  3 733,25 s obsahuje přehrávání i kontroly, zahřátí 26,10 s je mimo něj.
  Při importu se objevila varování OpenSpecFun_jll a Bzip2_jll.

[Souhrn](results/summary.json) · [Časy v ns](results/medium.toml.samples.tsv) ·
[Výsledek](results/medium.toml) · [Příkaz a nastavení](results/medium.started.json)

Ověření z kořene pracovní kopie na d8ad57f2

```sh
python3 -B diagnostics/ft-single-diagonal-replay/verify.py
python3 -B diagnostics/ft-single-diagonal-replay/analyze.py
```
