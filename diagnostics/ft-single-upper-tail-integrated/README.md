# Samostatný FTRAN se souvislými úseky a přednačtením v U

[Zapojení](reproduce/loader.jl) mění závěr samostatného FTRANu s fyzickým
pořadím řádků. [Výpočet span16x4](reproduce/span16x4.jl) navazuje na
[sloučení dělení a výstupní permutace](../ft-single-output-fusion-integrated/README.md).
Příprava pravé strany, L, historie, uložení spike, párový FTRAN, BTRAN
a aktualizace FT se nemění. Instalaci potvrzuje `single_upper_span16x4`.

## Výpočet a záložní cesty

- Konec U se prochází sestupně. Na 64bitovém ARM se přednačítají indexy
  a hodnoty sloupce vzdáleného o 16 pozic, pokud je stále v této části U.
  Zůstává původní kontrola diagonály i podmínka přeskočení nulového podílu.
  Smyčka načte čtyři dvojice indexu a koeficientu a provede odečty
  v původním pořadí i při opakovaných indexech. Zbytek zpracuje jednotlivě.
  Při prázdném sloupci, diagonále mimo konec nebo rozdílných délkách polí
  se použije původní `scatter!`.
- V ověřeném začátku U obsahují sloupce jen diagonálu. Pro sestupné
  dělení s výstupem se použijí již existující úseky, pokud je přepínač
  zapnutý, souhlasí pořadí řádků, výstupní permutace i stáří a seznam
  není prázdný. Části dlouhé alespoň osm položek se indexují souvisle.
  Kratší části i celý začátek při nedostupnosti úseků používají původní
  indexování přes obě permutace.
- O způsobilosti rozhodují stejné kontroly typu Float64, prostředí, vlastníka,
  pořadí, stáří a platnosti pole diagonál, aktivního seznamu, rozměrů
  a překryvu. Audit adaptivního FTRANu, počítání práce a neplatný začátek
  zachovávají původní substituci s odděleným výstupem. Nevhodný výstup
  nebo jeho překryv s pracovním vektorem či diagonálami vylučuje sloučení.
- Nulová nebo nekonečná diagonála či NaN vrátí dosud nezpracované sloupce
  původní smyčce. Poté se celý výstup zapíše v původním pořadí. Žádné
  dělení ani eliminace se neopakují. Primární a duální tolerance zůstávají
  10⁻⁷ a nulová 10⁻¹².

## Výkon a paměť

Ve [dvou obrácených párech na celém medium.mps](../ft-single-upper-tail-full/README.md)
při FT/240 připadlo na každý běh kandidáta 38 852 volání s úseky, jedno
s původním indexováním začátku U a 6 278 záložních volání. Pozdní návrat
kvůli neplatné diagonále nenastal. Změny jsou v sekundách vůči referenci.

| Operace | Průměr před | Průměr po | Změna v 1. páru | Změna ve 2. páru |
|---|---:|---:|---:|---:|
| U s výstupem | 115,63 | 104,85 | −11,72 | −9,84 |
| Samostatný FTRAN | 213,73 | 200,94 | −16,23 | −9,34 |
| Celé řešení | 3 612,03 | 3 598,26 | −41,63 | +14,08 |

[Při opakování na 706 stejných stavech a pravých stranách](../ft-single-upper-tail-screen/README.md)
zlevnila U s výstupem o 8,43 % a samostatný FTRAN o 5,53 %. V obou celých
párech zlevnily obě operace. Čas celého řešení kolísal i mimo samostatný
FTRAN, takže zrychlení celého řešení nelze spolehlivě potvrdit.

Kontrola kódu nezjistila zbytečný nový průchod vektorem, kopii, řešení
s bází ani nové trvale držené pole. Ověření dostupnosti úseků má konstantní
cenu na vhodné volání. Průchod jejich popisy je úměrný počtu úseků.
Přibývají nejvýše dva pokyny k přednačtení na pozici koncové části U.
Při refaktorizaci ani při aktualizaci FT nepřibývá údržba. Ověřovací
kopie, kontrola permutací a druhá substituce patří pouze do auditu prefixu.

[Samostatný test](cost.jl) používá 343 462 sloupců, z toho 278 784
s jedinou položkou v počáteční části, zjednodušený konec U a cyklický
posun výstupní permutace o 4 096 pozic. [Časy po zahřátí](results/cost.txt)
v µs jsou průměry z 32 dvojic v každém pořadí na ARM64. Obnova vstupu
a bitové porovnání obou vektorů jsou mimo měřený úsek.

Obě varianty po zahřátí alokovaly 0 B na volání.

| Vstup | U s výstupem před integrací | U s výstupem po integraci |
|---|---:|---:|
| Řídký, přibližně 0,1 % nenul | 1 069,49 | 932,96 |
| Hustý | 1 080,88 | 947,08 |
| Řídký, neplatné pole | 3 329,82 | 3 332,82 |

## Ověření

[Kontrola definic](reproduce/compare-live.jl) vybere z měřeného kódu
variantu `Val(8)` a dosadí pevnou vzdálenost 16 a načítání po čtveřicích.
Ověřuje shodu výpočetních definic i místa volání po odstranění měřicích
čítačů a časovačů. Kontroluje i zachování původní záložní metody.

[Cílené testy s kontrolou mezí](reproduce/fixtures.jl) zahrnují krátké
a dlouhé úseky, permutace, obě znaménka nuly, subnormální i neplatné
hodnoty, překryvy, nesprávné vlastníky, stáří a neplatné diagonály.
Zvlášť ověřují zbytky po čtveřicích, opakované indexy a neobvyklé
uložení diagonály. Prošlo 13 062 kontrol v běžném režimu a po 13 063
při auditu a počítání práce.

[Při opakování prvních 2 400 pivotů medium.mps](results/medium-prefix.toml) při
FT/240 se u všech 47 samostatných substitucí U shodovaly po jednotlivých
bitech pracovní vektor i permutovaný výstup s původním výpočtem. Pole
diagonál i úseky se použily 34krát, ve 13 případech se ověřila záloha.
Před použitím úseků audit navíc porovnal každý úsek s oběma permutacemi.
Počty uvádějí `single_upper_checks`, `single_upper_prefix_uses`
a `single_upper_span_uses` pouze v tomto auditu. Prošla i původní
ověření párového FTRANu včetně 25 porovnání po U.

### Kolísání dostupnosti úseků během auditu

V [prvním běhu](results/prefix-diagnostics/medium-prefix.toml) se pole
a úseky použily 33krát. Ověření všech 47 výsledků prošlo, kontrola
počtu použití proti předchozímu prototypu zachytila rozdíl 33 proti 34.
Opakování stejného běhu prošlo včetně původní kontroly počtu použití.
Oba běhy mají shodnou trajektorii i všechny numerické výsledky.

[Diagnostická úprava](results/prefix-diagnostics/trace.patch) sledovala
platnost před a po kontrolním výpočtu na kopii. V tomto samostatném
[běhu](results/prefix-diagnostics/run.log) bylo pole před kontrolou
použitelné 34krát a po ní 30krát. U volání 6, 20, 27 a 36 během kontroly
zanikly slabé odkazy na pořadí řádků. Faktor, U i stáří souhlasily.
Původní ochrana správně použila záložní smyčku. To vysvětluje, proč
může počet použití při auditu kolísat. První běh nezaznamenával stav
odkazů, proto nelze zpětně určit konkrétní volání. Ve všech třech
bězích se shodují i všechny body trajektorie. Kontrola vlastnictví
a původní podmínka počtu použití v hlavním auditu zůstávají platné.

### Doklady

[Doklady o integraci](results/integration-verification.json) zahrnují
devět nových běhů. Patří mezi ně afiro, sc50a, runtime.mps při FT/240
a FT/640, oba režimy monitoru, samostatné ověření vstupu pro medium.mps
na runtime.mps a prefix medium.mps. Výsledky, kontroly a počty odpovídají
předchozímu prototypu. Při importu byly hlášeny výstrahy OpenSpecFun_jll
a Bzip2_jll a v původním trasování upozornění na rozsah platnosti
proměnné `ex`.

[Ověření měřených běhů](reproduce/measured.py) čte [archivovaný
manifest](previous-prototype.json) a kontroluje původní nastavení a otisky
po překladu cest. Všechny čtyři běhy na celém medium.mps měly shodné
otisky pivotů a primárního řešení, bity cíle, 172 925 iterací, 744
refaktorizací a 2 883 kontrolních bodů. Po ověření definic, podkladů
a nastavení přebírá integrovaná verze [certifikát druhého běhu
kandidáta](../ft-single-upper-tail-full/results/span16x4-2.toml).

Ověření z kořene experimentální pracovní kopie

```sh
python3 -B diagnostics/ft-single-upper-tail-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-single-upper-tail-integrated/cost.jl
```
