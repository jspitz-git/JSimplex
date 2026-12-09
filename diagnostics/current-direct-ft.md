# Aktuální prototyp přímého FT

Aktuální experimentální verze je v
[ft-upper-fresh-refresh-integrated](ft-upper-fresh-refresh-integrated/README.md).

Po refaktorizaci může první úplná obnova seznamu U současně
vyplnit už vlastněné pole znamének diagonál. Znaménka se
zpřístupní až při jejich původním prvním použití. Pokud kontrola
diagonál selže nebo se připravená znaménka znovu zneplatní,
použije se původní obnova. Tolerance i kontroly zůstávají stejné.

V řídkém jednotkovém BTRANu Float64 se před substitucí Uᵀ
inicializují jen dosažené hodnoty. Znaménkové nuly doplní čtení
koeficientů a společné zachycení řádku pro FT s permutací pro
historii. Původní záložní cesty dostanou úplný vektor se správnými
znaménky nul.

Po jedné ověřené dokončené aktualizaci s původně plným seznamem
ověří obnova seznamu U sloupce z `f.support` a poslední sloupec.
Diagonály nejprve zkontroluje a pak doplní jejich znaménka.
V ostatních případech provede původní obnovu, včetně případů
s novým jednotkovým sloupcem, neplatnou diagonálou,
částečným seznamem nebo neověřenou cache.

Řídký jednotkový BTRAN Float64 používá bajtové pole znamének
diagonál U ve fyzickém pořadí řádků a koeficienty čte jen z dosažených
aktivních sloupců. Řídkou větev používá při nejvýše 128 dosažených
identitách a nejvýše
jedné na 64 aktivních sloupců. Po refaktorizaci se vazba na původní
pořadí zneplatní a při prvním použití se obsah pole obnoví. Při
stejné dimenzi se znovu použije buffer. Aktualizace doplní znaménka
v existující obnově seznamu U. Podmínky ověřené cache a
aritmetického prostředí, pořadí aritmetiky, kontrola konečnosti
i záložní průchody odpovídají předchozímu prototypu.

Při aktualizaci Float64 použije již ověřené diagonály U a seznam
dotčených sloupců k vyhledání začátku eliminace. U prázdného řádku stačí
kontrola aktuálního spike. Při zneplatnění cache nebo nevhodném
aritmetickém prostředí proběhne původní průchod, stejně jako u Float32.

Při předání výsledku pro steepest edge uchovává spike pivotového FTRANu
od prvního pivotu. Využívá dva stávající sloty. Aktualizace nadále
ověřuje identitu a přesnou shodu směru. Změněný směr se obslouží
původní rekonstrukcí.

Historie samostatného i společného FTRANu zapisuje hodnotu do cílového řádku
jednou na skupinu sousedních eliminací. Zpětný průchod BTRANu používá stejné
hranice skupin pro sdílené načtení řádku. Operace, která čte ze svého cíle,
tvoří samostatnou skupinu. Pořadí, koeficienty, kontroly konečnosti, záložní
průchody a tolerance odpovídají předchozímu prototypu. Index roste
přírůstkově pro aktivní cache řádků a reset jej zneplatní.

Základ v [ft-btran-history-integrated](ft-btran-history-integrated/README.md)
obsahuje i společný průchod pro zachycení řádku FT a permutaci do souřadnic
historie. Prototyp používá skalární proložený společný FTRAN, lokální
incidenci, přesnou cache U, připravený spike, spojené sestavení reprezentací,
přesné využití a řídkou větev BTRANu a adaptivní FTRAN. Proloženou cestu
volí `FT_PAIR_LAYOUT=interleaved`.

Běžný vstup je
[reproduce/direct-worker.jl](ft-upper-fresh-refresh-integrated/reproduce/direct-worker.jl).
Vstup pro ověření `medium.mps` je
[reproduce/medium-worker.jl](ft-upper-fresh-refresh-integrated/reproduce/medium-worker.jl).
Přesné zdroje, konfigurace, audity a hashe jsou v
[current-direct-ft.json](current-direct-ft.json).

## Ověřená konfigurace

Float64, dual/steepest_edge, přímý FT, legacy, presolve, scaling=auto,
jedno vlákno Julie a BLAS. Tři doplňkové volby presolve a row adapter
jsou vypnuté. Výchozí interval refaktorizace je 240. Hodnotu 640 zvolí
`FT_REFACTOR_INTERVAL=640`.

Běžný vstup vyřešil `runtime.mps` při FT/240 po 30 440 iteracích
a 131 refaktorizacích. Ověřený audit při FT/640 zopakoval
31 945 iterací a 53 refaktorizací. Původní certifikací prošly i
audity `afiro` a `sc50a` při FT/240. Oba režimy monitoru
korekcí byly ověřeny na `runtime.mps` při FT/640.
Primární a duální tolerance jsou 10⁻⁷ a nulová 10⁻¹².

`medium.mps` při FT/240 s refaktorizací při první výstraze BTRANu
zopakovalo v měřených párech 172 925 iterací, 744 refaktorizací,
bitově shodný cíl, otisk primárního řešení a shodu všech 2 883
kontrolních bodů. Ověření přebírá certifikaci této měřené větve
po porovnání výpočetních definic a ověření vstupního programu.
První obnovy se zkrátily o 0,79 s a 6,51 s a součet všech
obnov o 0,59 s a 4,68 s. Měření celého řešení vykazovalo
velký rozptyl mezi referencemi.
[Ověření vstupů a certifikace](ft-upper-fresh-refresh-integrated/results/integration-verification.json)
· [Měřené páry na medium.mps](ft-upper-fresh-refresh/results/summary.json)

## Navazující měření

Při shodných zdrojích, vstupu a nastavení lze převzít audit s hashem
v aktuálním manifestu. Výkonnostní srovnání použije čerstvá měření v obrácených
párech. Předchozí manifest je v
[archivované referenci](ft-upper-fresh-refresh-integrated/previous-prototype.json).

## Monitor korekcí BTRANu

Diagnostiku zapnete použitím
[`reproduce/ft-monitor-worker.jl`](ft-upper-fresh-refresh-integrated/reproduce/ft-monitor-worker.jl)
se stejnými argumenty a nastavením jako pro běžný vstup. Výchozí režim
`passive` pouze pozoruje. Volba `FT_BTRAN_MONITOR_MODE=refactor`
refaktorizuje při první výstraze v každém cyklu. Výsledný TOML obsahuje
sekci `btran_monitor` se souhrny po cyklech a v režimu `refactor`
také seznam `btran_alarm_refactorizations` se skutečnými zásahy.
Aktuální manifest uvádí cestu v položce `monitor_entrypoint.path`.
[Popis monitoru](ft-ftran-history-integrated/README.md#monitor-korekcí-btranu)

## Ověření uložených auditů na experimentální větvi

Příkaz z kořene repozitáře ověří výchozí commit, chráněné zdroje
a všech sedm uložených běhů.

```sh
python3 -B diagnostics/ft-upper-fresh-refresh-integrated/verify-descendant.py
```

Starší záznamy obsahují původní absolutní cestu
`/home/jspitz/JSimplex.jl`. Na Linuxu nebo pod WSL lze pracovní kopii
umístěnou jinde zpřístupnit pod touto cestou jen pro čtení uvnitř
samostatného prostředí `bubblewrap`. Příkaz spusťte z kořene této kopie.

```sh
bwrap --ro-bind / / --dev /dev --bind /tmp /tmp \
  --ro-bind "$(pwd -P)" /home/jspitz/JSimplex.jl \
  --chdir /home/jspitz/JSimplex.jl -- \
  python3 -B diagnostics/ft-upper-fresh-refresh-integrated/verify-descendant.py
```

Větev zahrnuje podklady, jejichž kontrolní součty čte zděděný audit,
včetně vstupů a snímků stavů.
