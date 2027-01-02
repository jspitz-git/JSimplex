# Samostatná substituce U po čtveřicích na medium.mps při FT/240

K měření celého řešení doporučuji **block4**. Proti současnému
[span16x4](../ft-single-upper-tail-integrated/README.md) zachovává
přednačtení o 16 sloupců i původní záložní cestu. Mění jen zpracování
souvislých úseků v ověřeném začátku U. Na 605 vhodných vzorcích ušetřil
u U s výstupem 8,61 % a u samostatného FTRANu 4,93 %. Prototyp zůstává
na `4062e89d`.

## Měření na shodných stavech a pravých stranách

Vážené průměry v µs na volání po zahřátí zahrnují i 101 vzorků bez
použitelného pole diagonál. Záporná procenta znamenají zkrácení času.
Čas U zahrnuje ověření připravenosti, sestupnou substituci i zápis výstupu.
Samostatný FTRAN navíc zahrnuje přípravu, L, historii, permutace
a případné uložení podkladů k aktualizaci. Při 97 vzorcích již jednorázovou
obnovu neplatného seznamu sloupců provedlo živé volání.

| [Varianta](kernel.jl) | U s výstupem | Změna | Samostatný FTRAN | Změna |
|---|---:|---:|---:|---:|
| 0 span16x4 | 1 967,48 | — | 3 103,93 | — |
| 1 hint32 | 1 956,17 | −0,57 % | 3 091,30 | −0,41 % |
| 2 block4 | 1 868,75 | −5,02 % | 3 001,47 | −3,30 % |
| 3 unit4 | 1 878,73 | −4,51 % | 3 011,76 | −2,97 % |
| 4 zero4 | 1 913,03 | −2,77 % | 3 050,02 | −1,74 % |
| 5 direct16 | 1 971,32 | +0,20 % | 3 106,74 | +0,09 % |
| 6 direct32 | 2 024,47 | +2,90 % | 3 160,57 | +1,82 % |
| 7 block_sparse | 1 875,13 | −4,69 % | 3 013,25 | −2,92 % |
| 8 block32 | 1 864,01 | −5,26 % | 2 998,52 | −3,40 % |

Úspora block4 v µs proti span16x4. AB znamená, že reference předcházela
kandidátovi, BA opačné pořadí. Poslední sloupec uvádí počet vzorků
s nižším průměrným časem kandidáta.

| Rozsah a operace | Průměr | 95% interval | AB | BA | Rychlejší |
|---|---:|---:|---:|---:|---:|
| Vše, U s výstupem | 98,73 | 62,97 až 146,17 | 81,79 | 115,66 | 607/706 |
| Vše, FTRAN | 102,46 | 66,32 až 151,10 | 86,84 | 118,08 | 582/706 |
| Vhodné, U s výstupem | 98,95 | 77,44 až 112,72 | 110,37 | 87,53 | 560/605 |
| Vhodné, FTRAN | 103,58 | 81,56 až 118,51 | 116,46 | 90,70 | 535/605 |

U vhodných volání klesl čas U z 1 148,93 na 1 049,98 µs a FTRANu
z 2 101,92 na 1 998,33 µs. V každém pásmu stáří historie po 60 krocích
klesl průměr U o 5,75 až 10,03 %. Při 38 852 voláních s úseky vychází
orientační úspora FTRANu na 4,0 s za řešení. Při přepočtu se započítává
pouze část s použitelnými úseky. Vliv na čas celého řešení se neměřil.

### Výběr kandidáta

- **block4** ověří čtyři nenulové konečné diagonály před prvním dělením.
  Každá absolutní hodnota Float64 musí mít bitovou reprezentaci včetně
  krajů mezi 1 a `0x7fefffffffffffff`. Nula po odečtení jedničky v UInt64
  přeteče mimo rozsah. Při neúspěchu se obnoví jednotlivé kontroly od
  nejvyššího indexu dané čtveřice. Původní záloha začne na první neplatné
  diagonále. Žádné dělení se neopakuje. Kontrola rozsahu pokrývá celý
  souvislý úsek. Pracovní vektor a výstup se nepřekrývají, diagonála
  i výsledek mají v každém sloupci vlastní pozici.
- **block32** přidává přednačtení o 32 místo 16 sloupců v koncové části U.
  Má nejnižší průměr, ale proti block4 vyšla úspora U pouze 4,73 µs
  (−11,86 až 24,96 µs) a FTRANu 2,95 µs (−15,64 až 23,79 µs).
  Rozdíl mění znaménko podle pořadí. Samotné prodloužení přednačtení
  **hint32** nemá přesvědčivý přínos.
- **unit4** u čtyř diagonál ±1 a konečných vstupů a **zero4** u čtyř
  nulových vstupů zkusily nahradit dělení přenosem znaménka pomocí XOR.
  Obě znaménka nuly se zachovávají. Další testy nepřinesly výhodu
  proti prostému dělení po čtveřicích.
- **direct16** a **direct32** zkusily v případě nedostupného pole diagonál
  při splnění podmínek číst jen skutečné sloupce U s přednačtením a
  čtveřicemi koeficientů. Kontrola diagonály a pořadí odečtů zůstaly
  zachovány. Pro audit, počítání práce a nevyhovující vstupy zůstává
  původní smyčka. **block_sparse** kombinuje block4 a direct16 pouze na
  řídkých vstupech bez použitelného pole. Ani tato změna se nevyplatila.
  Na 92 řídkých vzorcích bez pole byla U u block_sparse v průměru
  o 106,39 µs dražší než u block4. [Rozdělení podle vstupů](results/strata.json).

### Rozptyl a mimořádně dlouhá volání

Ze 101 vzorků bez pole pocházelo 86 z původní matice, z nich 83 při
hodnotě počítadla pivotů 172 891. Nelze je považovat za stejný počet
nezávislých stavů. U výchozí smyčky v tomto místě jeden čas U dosáhl
62,23 ms při zbývajících třech časech 7,43 až 9,72 ms. Zdánlivá úspora
block4 na nezměněné záložní cestě 97,37 µs má interval od −118,57 do
423,62 µs. Po použití mediánu čtyř časů na každém vzorku se mění na
ztrátu 42,65 µs. Proto ji do odhadu přínosu nezapočítávám.

Naopak v jednom vhodném vzorku při pivotu 135 690 měl block4 čas U
22,65 ms proti 1,48 až 1,59 ms u ostatních opakování. Při použití mediánů
na všech 605 vhodných vzorcích ušetřil block4 v U 105,54 µs a block32
106,22 µs. U samostatného FTRANu šlo o 108,38 a 108,11 µs.
[Kontrola citlivosti](results/robust.json) zachovává všechna měření.

## Kontroly a náklady

Živý výpočet používá aktuální prototyp. Po ověření otisků a nastavení
byl převzat [uložený audit](manifest.log). Při každém přehrání se
bitově porovnává výstup, pracovní vektor a při přípravě aktualizace
také spike a směr. Kontrolují se vstupy, stav faktoru, diagonály a soulad
úseků s oběma permutacemi. Pořadí eliminací, kontroly a tolerance
10⁻⁷ pro primární i duální přípustnost a 10⁻¹² pro nulu zůstávají stejné.

[Cílené testy](fixtures.jl) s kontrolou mezí zahrnuly i neplatné diagonály,
překryvy, neplatná metadata, duplicitní cíle, obě znaménka nuly, NaN,
nekonečna a subnormální hodnoty. Prošlo 39 921 kontrol v běžném režimu
a po 39 922 při auditu a počítání práce. Srovnávací test jednotlivých
dělení používá samostatnou funkci pro dělení uložených argumentů.
Přímý výraz se dvěma zápornými znaménky v první verzi testu vedl při
NaN k odlišnému znaménku. Bitová kontrola zůstala zachována.

U block4 jsem nezjistil nový průchod vektorem, kopii, další řešení s bází
ani nové trvale držené pole. Přibývá kontrola rozsahu na souvislý úsek
od osmi prvků. Chybná čtveřice může vyvolat nejvýše čtyři opakované
kontroly diagonály. Při aktualizaci FT ani při refaktorizaci nepřibývá
práce. Na prvním vhodném vzorku vykázalo všech devět jader U po zahřátí
0 B alokací. [Samostatné porovnání](cost.jl) na 343 462 sloupcích s dlouhými
úseky, cyklickou permutací a zjednodušeným koncem U má po 32 dvojicích
v obou pořadích. [Výsledky v µs po zahřátí](results/cost.log) pro block4
při 0 B alokací ve všech případech uvádí tabulka.

| Vstup | span16x4 | block4 |
|---|---:|---:|
| Řídký | 900,51 | 778,72 |
| Hustý | 909,30 | 778,70 |
| Řídký bez platného pole | 3 368,59 | 3 378,04 |
| Hustý bez platného pole | 3 382,27 | 3 390,28 |

## Postup

Julia 1.13.0 ARM64, jádro 2, jedno vlákno Julie i BLAS. Duální steepest
edge, FT/240, první výstraha BTRANu, presolve a automatické škálování.
Zkouška na 960 iteracích ověřila 1 886 přehrání. [Živý běh](results/medium.toml)
skončil OPTIMAL po 172 925 iteracích a 744 refaktorizacích. Shodují se
otisky pivotů, cíl, primární řešení, monitor, certifikace a všech 2 883
kontrolních bodů. Čas 3 667,22 s zahrnuje diagnostiku. Zahřátí trvalo
27,05 s. Při importu se objevila upozornění OpenSpecFun_jll a Bzip2_jll.

[Přehrávač](replay.jl) s pevným semenem vybral ze 45 131 volání jedno
z každých 64 a jedno z posledních 11. Váha odpovídá počtu volání ve skupině.
Pole diagonál bylo použitelné 38 853krát, z toho úseky 38 852krát.
Na 706 vzorcích při 624 hodnotách počítadla pivotů bylo ověřeno 32 476
přehrání včetně zahřátí a obnovení výsledku. Na dobu přehrání se pozastavuje
GC kvůli slabým odkazům na pořadí. Každý vzorek používá dvě náhodné
permutace variant a jejich obrácená pořadí, celkem 2 824 měření na variantu.
[Analýza](analyze.py) používá 3 000 bootstrapových výběrů bloků čtyř
sousedních vzorků. Intervaly vyjadřují rozptyl uvnitř tohoto procesu
bez korekce na výběr nejlepší varianty.

[Časy v ns](results/medium.toml.samples.tsv) · [Souhrn](results/summary.json)
· [Příkaz a nastavení](results/medium.started.json)

Ověření z kořene experimentální pracovní kopie na commitu 4062e89d

```sh
python3 -B diagnostics/ft-single-upper-block-screen/verify.py
python3 -B diagnostics/ft-single-upper-block-screen/analyze.py
python3 -B diagnostics/ft-single-upper-block-screen/strata.py
python3 -B diagnostics/ft-single-upper-block-screen/robust.py
(cd diagnostics/ft-single-upper-block-screen && sha256sum -c SHA256SUMS)
```
