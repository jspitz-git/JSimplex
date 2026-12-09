# Ověření pole znamének v celém řešení

Pokus vychází z aktuálního přímého FT s průchodem po intervalech
mezi dosaženými sloupci U. Kód kandidáta je v diagnostickém vstupu
a datum ani obsah označeného aktuálního prototypu se při měření nemění.

Pole obsahuje jeden bajt na fyzický řádek a patří existujícímu
kontextu řídkého BTRANu. Po úspěšné výměně faktoru se vazba na původní
pořadí zahodí. Při prvním vhodném jednotkovém BTRANu se pole znovu
naplní z již ověřené diagonály. Při stejné dimenzi se použije
stejný buffer. Při změně dimenze se původní kontext zahodí.

Obnova seznamu U zapíše znaménka dotčeného suffixu v jejím stávajícím
průchodu. Při neověřené diagonále se příznak platnosti pole zahodí a
použijí se původní podmínky výpočtu. U jednotkového BTRANu se zachovají
znaménka nul, pořadí odčítání a dělení, numerické kontroly i tolerance.
Při výpočtu s hustším dosahem zůstává dřívější průchod.

## Cena práce a paměti

Kandidát přidává jednu obnovu obsahu při prvním použití po refaktorizaci.
Mezi refaktorizacemi se znaménka doplní v již nutné obnově seznamu U.
Řídké Uᵀ nahradí nepřímá čtení diagonál a rozptýlené zápisy nul
souvislým zápisem vektoru. Přidává levné obnovení počátečních hodnot
nejvýše 128 dosažených řádků. Revize nenašla další řešení s bází ani
další průchod maticí při běžné aktualizaci FT. Náklady první obnovy,
opakovaného zápisu znamének a většího pole jsou zahrnuté v čase
celého řešení. Při 343 462 fyzických řádcích je datový obsah pole
přibližně 335 KiB.

## Reprodukce

Spouštět z kořene repozitáře. Test životního cyklu ověřuje i znovupoužití
bufferu, přechod na jiné pořadí a oddělení kontextů. Audit na
`runtime.mps` při FT/640 porovnává otisky numerických kontrol i úplné
výsledky jednotkových BTRANů s původní cestou.

```sh
julia --startup-file=no diagnostics/ft-upper-signs-full/reproduce/cache-check.jl
python3 diagnostics/ft-upper-signs-full/run.py runtime:signs:1
python3 diagnostics/ft-upper-signs-full/run.py
python3 diagnostics/ft-upper-signs-full/run.py summarize
```

Dvojice měření `medium.mps` při FT/240 běží bez souběhu na jádře 2
s jedním vláknem Julie a BLAS. V obou větvích je refaktorizace při
první výstraze BTRANu. Každá dvojice obsahuje čerstvou referenci.
Čas měření nezahrnuje zahřátí. Kompilace, GC, použité paměťové
maximum a alokace se ukládají samostatně.

## Výsledky

| Pořadí běhů | Reference | Pole znamének | Změna času |
|---|---:|---:|---:|
| Reference → kandidát | 6 121,02 s | 5 413,98 s | −707,03 s (−11,55 %) |
| Kandidát → reference | 5 689,00 s | 5 069,90 s | −619,09 s (−10,88 %) |

Všechny čtyři běhy `medium.mps` skončily jako `OPTIMAL` a prošly
původní certifikací. Každý zopakoval 172 925 iterací,
744 refaktorizací, bitově shodný cíl a otisk primárního řešení.
Všech 2 883 kontrolních bodů průběhu souhlasilo bajt po bajtu.
Primární a duální tolerance byly 10⁻⁷ a nulová 10⁻¹².
Auditní čítače `diagonal_signs` se při časování neaktualizují.

Kumulativně přibylo 6,3 MB a 7,3 MB alokované paměti z přibližně
349,6 GB na celý běh. Naměřené maximum RSS stouplo o 148 MB
a 227 MB. Jde o maximum celého procesu. Datový obsah jednoho
pole pro hlavní redukovaný faktor je 343 462 bajtů.

Audit `runtime.mps` při FT/640 zopakoval otisky průběhu, původní
certifikaci i 31 909 bitových porovnání jednotkových BTRANů
s původní cestou. Zaznamenal 52 naplnění pole, z toho 50 znovupoužití
bufferu, 50 zneplatnění a 31 733 aktualizací jeho suffixu.
Ověřil 3 952 765 znamének. V kontrolních bodech po refaktorizaci
se proti referenci zvětšil dosažitelný kontext nejvýše o velikost
pole a 56 B evidence, takže se v kontextu nedrželo staré pořadí U.

[Souhrn a data jednotlivých běhů](results/summary.json)

## Aktuální vstupy prototypu

Běžný vstup je [direct-worker.jl](reproduce/direct-worker.jl).
Pasivní monitor i refaktorizaci při první výstraze nabízí
[ft-monitor-worker.jl](reproduce/ft-monitor-worker.jl).
Oba vstupy načítají stejné jádro jako dokončené páry na
`medium.mps`.

Nové audity běžného vstupu prošly na `afiro`, `sc50a`
a `runtime.mps` při FT/240. Oba režimy monitoru zopakovaly
referenční numerické výsledky a záznamy výstrah na
`runtime.mps` při FT/640. Dřívější audit FT/640 a celé běhy
`medium.mps` byly převzaty po ověření hashů zdrojů a vstupů
i shody voleb řešiče.
[Ověření vstupů](results/integration-verification.json)

Pro opakování integračního ověření lze použít následující příkazy.

```sh
python3 diagnostics/ft-upper-signs-full/reproduce/audit.py
python3 diagnostics/ft-upper-signs-full/verify-entrypoints.py 2 runtime-240-audit:integrated:1
python3 diagnostics/ft-upper-signs-full/verify-entrypoints.py 3 afiro-240-audit:integrated:1 sc50a-240-audit:integrated:1
python3 diagnostics/ft-upper-signs-full/verify-entrypoints.py 4 runtime-640-passive:integrated:1 runtime-640-refactor:integrated:1
```
