# Přednačtení a čtveřice v párové substituci U

[Integrované jádro](reproduce/lookahead.jl) zpracovává v sestupném průchodu
čtyři indexy a koeficienty téhož sloupce najednou. Každou aktualizaci
provede v původním pořadí, i když se cílové řádky opakují. Zbytek zpracuje
po dvou a po jednom. Na ARM64 přednačítá začátky neprázdných polí indexů
a hodnot o 16 pozic dopředu ve směru průchodu. Přednačtení zůstává za
hranicí odložených dělení. Na ostatních architekturách se používají
čtveřice bez přednačtení. Tam jsme výkon neměřili.

Při prázdném sloupci, nekanonické diagonále nebo odlišné mapě řádků
se dál volá původní `physical!`. Kontrola diagonály před dělením,
přeskakování nul, tolerance, adaptivní výstup a záložní cesta pro celou
substituci zůstávají stejné. [Zapojení](reproduce/loader.jl) se týká
běžného vstupu, monitoru i vstupu pro velkou úlohu. Výsledná položka
`paired_upper_lookahead` potvrzuje instalaci jádra. Výchozí interval je FT/240.

## Přínos a náklady

Ve [dvou obrácených párech před integrací](../ft-paired-upper-lookahead-full/README.md)
na celém `medium.mps` při FT/240 na ARM64 se párová substituce U s výstupem
zkrátila o 47,08 a 59,13 s. Celé řešení se zkrátilo o 53,68 a 68,08 s.
Všechna čtyři řešení měla 172 925 iterací a 744 refaktorizací. Dva páry
nestačí k přesnému určení úspory mimo substituci U.

Přibyl přístup k budoucímu sloupci a nejvýše dva pokyny k přednačtení
na způsobilý sloupec. Nenašel jsem zbytečnou další práci ani paměťové
náklady. Nepřibyl průchod vektorem, kopie, řešení soustavy, trvalé pole
ani údržba při aktualizaci nebo refaktorizaci. Počet aritmetických operací
zůstal stejný. Cílené testy po zahřátí nezjistily alokace jádra.

## Ověření

Z kořene pracovní kopie lze zkontrolovat [uložené podklady](results/integration-verification.json).

```sh
python3 -B diagnostics/ft-paired-upper-lookahead-integrated/reproduce/audit.py
```

[Porovnání výpočetních definic](reproduce/compare-live.jl) ověřuje shodu
s měřeným `prefetch16_four` po odebrání časovačů, výběru jediné varianty
a vynechání přístupu k budoucímu sloupci mimo ARM64.
[Ověření měření](reproduce/measured.py) kontroluje zdroje, vstup, nastavení,
pořadí běhů i výsledky proti [archivovanému prototypu](previous-prototype.json).
Z měřených běhů přebíráme certifikaci celého modelu včetně shody 2 883
kontrolních bodů, bitů cíle a otisku primárního řešení.

[Samostatné testy](reproduce/fixtures.jl) pokrývají hranici přednačtení,
instrukce ARM64, krátké, řídké i husté sloupce, znaménkové nuly, opakované
cíle a záložní průchod. Devět nových běhů zahrnuje běžné řešení i audit
`runtime.mps` při FT/240, audit při FT/640, malé modely `afiro` a `sc50a`,
oba režimy monitoru, vstup pro velkou úlohu a prvních 2 400 pivotů
`medium.mps` při FT/240. V tomto posledním běhu se 25krát bitově
porovnávají oba výstupy a oba pracovní vektory s původním výpočtem.
