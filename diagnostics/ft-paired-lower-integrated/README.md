# Seznam aktivních sloupců L v párovém FTRANu

[Integrovaná substituce](reproduce/lower.jl) zachová v původním pořadí
všechny sloupce L, které mají pod diagonálou alespoň jednu uloženou
položku. To zahrnuje explicitní nuly. O použití jedné nebo obou pravých
stran rozhodne až při průchodu, po všech předchozích aktualizacích.
Volá stejné jádro pro zpracování sloupce. Žádná tolerance se nemění.

Podmínkou je původní úspěšné ověření L s jednotkovou diagonálou, správným
pořadím indexů a konečnými koeficienty. Seznam se používá jen v běžném
skalárním proloženém režimu Float64. Při auditu, při chybějícím či neplatném
ověření polí CSC nebo při více než min(⌊n/8⌋, 65 536) mimodiagonálních
položkách zůstává původní smyčka. Ostatní režimy, kontroly rozměrů,
aliasů a aritmetického prostředí i záložní řešení zůstávají beze změny.

[Zapojení](reproduce/loader.jl) mění jediné volání v párovém FTRANu.
Při prvním použití po změně ověření se seznam přestaví, i kdyby rozměry
a počet položek zůstaly stejné. Nové ověření se k seznamu přiřadí až po
jeho dokončení. V bloku až 64 sloupců L již ověřené jako jednotková dolní
trojúhelníková matice lze přeskočit celý blok, pokud počet uložených
položek přesně odpovídá počtu sloupců.

## Náklady

Ve [dvou obrácených párech před integrací](../ft-paired-lower-full/README.md)
na celém `medium.mps` při FT/240 klesl čas L včetně údržby z 48,309
na 1,098 s a z 48,824 na 1,086 s. Údržba zabrala 0,208 a 0,217 s
včetně 721 sestavení. Počet navštívených sloupců klesl o 99,69 %.
Včetně navazujících operací byla úspora 44,40 a 46,22 s. Změny času
celého řešení měly opačná znaménka (+16,74 a −103,02 s).

Každá úloha Julie používá vlastní opakovaně využitelné pole indexů.
Jeho kapacita přetrvává do zániku úlohy. Měřená varianta na celém
modelu potřebovala nejvýše 5 937 indexů a kapacitu 51 KiB. Ověření
odkazuje na pole matice pouze slabými odkazy. Běžné volání navíc
vyhledá a porovná záznam o ověření. Při aktualizaci FT nepřibyla
žádná údržba. Nenašel jsem zbytečnou kopii, další řešení soustavy ani
dodatečný úplný průchod maticí při běžné substituci.

[Samostatná zkouška po integraci](cost.jl) s 343 462 sloupci a 1 098
aktivními sloupci i s aktivními všemi sloupci kromě posledního ověřuje
shodu obou výsledků a výběr cesty. [Po zahřátí](results/cost.txt)
byly obě cesty bez alokací. Každý vzorek zahrnuje 128 volání, bez přípravy
vstupů, sestavení seznamu a kompilace. Souběžně probíhaly jiné zkoušky.
Tyto syntetické časy slouží pouze ke kontrole nákladů jádra.

## Ověření

Z kořene pracovní kopie lze zkontrolovat [uložené podklady](results/integration-verification.json)
a samostatně zopakovat zkoušku alokací.

```sh
python3 -B diagnostics/ft-paired-lower-integrated/reproduce/audit.py
julia --startup-file=no -O1 -g0 diagnostics/ft-paired-lower-integrated/cost.jl
```

[Porovnání definic](reproduce/compare-live.jl) kontroluje shodu sestavení,
výběru sloupců a aritmetiky s měřenou větví `index` po odstranění měření
a počítadel. Původní experiment používal jeden seznam na proces. Integrované
jádro ho získává pro aktuální úlohu a při starší variantě ověřování L
použije původní smyčku. [Ověření měření](reproduce/measured.py) ověřuje
zdroje, vstup, nastavení a výsledky proti [předchozí verzi](previous-prototype.json).
Certifikace celého `medium.mps` pochází z měřených běhů před integrací.

[Cílené testy](reproduce/fixtures.jl) zahrnují změnu polí při stejném
počtu položek, zneplatnění, odmítnutí faktoru, oddělení úloh, okraje
bloků, znaménkové nuly, závislosti a záložní smyčku. Devět nových běhů
pokrývá běžný vstup a audit `runtime.mps` při FT/240, audit při FT/640,
modely `afiro` a `sc50a`, oba režimy monitoru, vstup pro velkou úlohu
a prvních 2 400 pivotů `medium.mps` při FT/240. Jen poslední zkouška
přehrává každou párovou substituci L původní smyčkou a bitově porovnává
oba výsledky. Současně zachovává 25 kontrol výstupních a pracovních
vektorů po U.
