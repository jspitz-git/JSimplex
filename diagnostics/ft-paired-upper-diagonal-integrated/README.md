# Jediná kontrola diagonály v párové substituci U

Párová substituce v proloženém Float64 FTRANu používá jednu kontrolu
posledního fyzického indexu a společného mapování řádků. Ověřená pozice
určuje diagonálu pro dělení i konec průchodu mimodiagonálními koeficienty.
U sloupce pouze s diagonálou odpadá příprava prázdné mimodiagonální
smyčky. Při prázdném sloupci, jiné pozici diagonály či jiné mapě se
použije původní logické hledání a stejný záložní průchod koeficienty.
Dělení, pořadí aritmetiky, podmínky adaptivního přeskakování nul,
kontroly rozměrů a aliasů i publikace připraveného spike jsou původní.

Změna je součástí [běžného vstupu](reproduce/direct-worker.jl),
[vstupu s monitorem BTRANu](reproduce/ft-monitor-worker.jl) a
[vstupu pro medium.mps](reproduce/medium-worker.jl). Aktivuje se v
původním proloženém režimu `FT_PAIR_LAYOUT=interleaved`. Při práci
na jiném váhování nebo mimo původní způsobilost párového FTRANu
nadále rozhodují existující podmínky řešiče.

## Výpočetní práce a výsledky

Porovnání definic ověřuje identickou aritmetiku měřeného a integrovaného
kandidáta i shodu zbytku původního párového řešení po nahrazení jediného volání.
Při každé párové substituci se prochází stejný seznam aktivních sloupců.
Změna nepřidává průchod, kopii, alokaci ani trvale držené pole.
Na ověřených sloupcích používá zjištěnou pozici diagonály dvakrát, včetně
vynechání prázdných průchodů. Záložní numerické operace se zachovaly.

Na celém `medium.mps` při FT/240 měřené jádro zkrátilo párovou
substituci U o 3,41 a 55,02 s. Celé řešení se změnilo o +20,06 a −64,96 s,
s totožnou trajektorií. Rozptyl následného měření stejného jádra na stejných
stavech omezuje jistotu o velikosti úspory. [Měřené páry](../ft-paired-upper-diagonal-full/README.md)

## Numerické ověření

Nové audity běžného a monitorovaného vstupu zopakovaly certifikované
výsledky `afiro`, `sc50a` a `runtime.mps`. Ověřen byl také běžný
párový postup porovnáním s oddělenou substitucí pravých stran v auditním
režimu. U `runtime.mps` byly použity intervaly 240 a 640 včetně režimů
monitoru na intervalu 640. Vstup s trajektorií zopakoval i prvních
2 400 pivotů `medium.mps` a všech 40 kontrolních bodů.

Certifikace celého `medium.mps` vychází z měřeného kandidáta po kontrole
shody kódu, vstupu, numerických nastavení a otisků archivních podkladů.
Každý měřený běh zopakoval 172 925 iterací, 744 refaktorizací a všech
2 883 kontrolních bodů. Tolerance zůstaly 10⁻⁷ pro primární a duální
přípustnost a 10⁻¹² pro nulovou toleranci.
[Záznam ověření](results/integration-verification.json)

Příkaz z kořene repozitáře ověří uložené audity i návaznost na předchozí
prototyp. Cesty z archivních záznamů se překládají podle polohy kopie.

```sh
python3 -B diagnostics/ft-paired-upper-diagonal-integrated/reproduce/audit.py
```
