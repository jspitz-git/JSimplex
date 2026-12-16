# Přímý průchod v párové substituci U

Při párovém FTRANu načítá sestupná část substituce U dva sousední
koeficienty téhož sloupce spolu s jejich indexy. Každý člen se použije
samostatně a v původním pořadí, i kdyby oba mířily do téhož řádku.
Při lichém počtu členů se poslední použije jednou. Dělení Float64,
podmínky přeskakování nul a tolerance se nemění.

[Nové jádro](reproduce/tail.jl) pracuje za ověřeným počátečním úsekem.
V této části se čte přímo sloupec U. Před dělením se ověřuje přítomnost
diagonály na poslední pozici a shoda mapy fyzických řádků. Při prázdném
sloupci, neočekávaném posledním indexu nebo jiné mapě se daný sloupec
zpracuje původní funkcí `physical!`. Při průběžném auditu, nezpůsobilém
poli diagonál nebo nulové hranici zůstává původní větev pro celou substituci.

[Zapojení](reproduce/loader.jl) ponechává adaptivní výstup ověřeného
počátečního úseku, pole diagonál a jeho obnovu. Nové jádro je součástí
běžného vstupu, vstupu s monitorem i vstupu pro `medium.mps`. Položka
`paired_upper_direct_tail` ve výsledku označuje instalaci této verze.
Výchozí interval je FT/240. Žádné nové nastavení není potřeba.

## Náklady

Ve [dvou obrácených párech před integrací](../ft-paired-upper-tail-full/README.md)
na `medium.mps` při FT/240 se párová substituce U zkrátila o 110,75
a 103,84 s, celé řešení o 116,27 a 78,68 s. V obou párech se počet
iterací a refaktorizací nezměnil. Úspora celé úlohy má větší rozptyl.

Nenašel jsem další zbytečné průchody ani paměťové náklady. Na navštívený
sloupec odpadá dotaz do pomocného pole, u jednotlivých zbývajících
jednopoložkových sloupců se proto čte i sloupec. Načtení dvou členů
používá jen lokální hodnoty. Nepřibyla žádná kopie, řešení soustavy,
trvale držené pole ani údržba při refaktorizaci. Počet aritmetických
operací se nemění. Cílené testy po zahřátí včetně hustého sloupce
a záložní cesty nezjistily žádné alokace. Časovače a ostatní
experimentální varianty nejsou součástí nového jádra.

## Ověření

Z kořene pracovní kopie lze ověřit [uložené podklady](results/integration-verification.json).

```sh
python3 -B diagnostics/ft-paired-upper-tail-integrated/reproduce/audit.py
```

[Kontrola výpočetních definic](reproduce/compare-live.jl) porovná
smyčky a navazující operace s variantou `direct_unroll` po odstranění
časovačů a nedosažitelných větví experimentu. [Kontrola měření](reproduce/measured.py)
ověří archivované otisky, vstup, nastavení, pořadí a výsledky čtyř
úplných běhů i kontrolní běh. Z těchto měření se přebírá certifikace
celého `medium.mps` se shodou všech 2 883 kontrolních bodů.

[Samostatné testy](reproduce/fixtures.jl) pokrývají krátké a husté
sloupce, opakovaný cíl, nulové složky, odlišnou mapu a záložní cestu.
Nové numerické běhy ověřují běžný výpočet `runtime.mps` při FT/240,
audity při FT/240 a FT/640, malé modely `afiro` a `sc50a`, oba režimy
monitoru a načtení přes vstup pro velkou úlohu. Na prvních 2 400
pivotech `medium.mps` při FT/240 se navíc porovnávají oba výstupy
i oba pracovní vektory s původním výpočtem. Původní manifest je
[archivován](previous-prototype.json).
