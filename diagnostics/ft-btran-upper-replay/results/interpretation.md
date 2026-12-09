# Stejné vstupy FT/640 pro Uᵀ a historii BTRANu

Z ověřeného referenčního solve runtime.mps bylo zachyceno 21 skutečných faktorů a pravých stran těsně před BTRANem. Historie na nich má 0–600 aktualizací. Vstupy tvoří 15 jednotkových a 6 obecných pravých stran. U 12 stavů čekal seznam sloupců na obnovu a u 15 stavů se uplatnila řídká větev U. Každý přehrávač ověřil hashe faktorů, pravých stran a bitově přesné výstupy plných BTRANů.

## Změna času Uᵀ se seskupením

| Uspořádání | Režim | Změna součtu ve dvou pořadích | Medián změn po stavech |
|---|---|---:|---:|
| Samostatné procesy | Samotné Uᵀ | -4,18 % / +2,62 % | -7,05 % / +3,38 % |
| Samostatné procesy | Celý BTRAN, obnovený stav seznamu U | -5,56 % / -0,31 % | -4,03 % / +0,01 % |
| Samostatné procesy | Celý BTRAN, zahřátý seznam U | -7,08 % / +0,19 % | -14,48 % / +0,48 % |
| Přepnutí v témže procesu | Celý BTRAN, obnovený stav seznamu U | -2,46 % / +0,09 % | -1,25 % / +1,36 % |
| Přepnutí v témže procesu | Celý BTRAN, zahřátý seznam U | -1,52 % / +0,64 % | -0,48 % / +0,22 % |

Záporné hodnoty znamenají kratší čas kandidáta. Rozsah Uᵀ zahrnuje původní výpočet, dosažitelnost a přípravu seznamu sloupců. Inicializace pravé strany zůstává před jeho stopkou. Součty se počítají ze stejných stavů a stejných dávek.

## Úplný BTRAN a historie v přehrání

| Uspořádání | Režim | BTRAN ve dvou pořadích | Historie ve dvou pořadích |
|---|---|---:|---:|
| Samostatné procesy | Celý BTRAN, obnovený stav seznamu U | -7,62 % / -4,44 % | -34,75 % / -35,04 % |
| Samostatné procesy | Celý BTRAN, zahřátý seznam U | -9,10 % / -5,01 % | -37,16 % / -37,32 % |
| Přepnutí v témže procesu | Celý BTRAN, obnovený stav seznamu U | -6,07 % / -4,22 % | -36,32 % / -34,51 % |
| Přepnutí v témže procesu | Celý BTRAN, zahřátý seznam U | -6,07 % / -3,80 % | -34,80 % / -34,58 % |

BTRAN zahrnuje přípravu seskupení a původní dokončení. Čas historie se vztahuje na samotné přehrání eliminací. Samostatné procesy používají zkompilované větve z původního experimentu ve dvojicích R1 C1 C2 R2. V témže procesu se střídá původní a seskupený průchod v pořadí RCCR a CRRC po jednotlivých stavech. Kód Uᵀ, fyzická pole faktoru a pracovní vektory jsou uvnitř tohoto přepínání totožné.

Každá měřená dávka obsahuje 128 po sobě jdoucích volání. V režimu obnoveného stavu se u původně neaktualizovaných seznamů obnoví jejich stav před dalším voláním. Zahřátý režim ponechává metadata z předchozího volání. Ověření výstupu následuje po dávce. Přehrání zachovává numerické kontroly, tolerance a pořadí. Opakování stejného faktoru odděluje vliv jedné historie na následující Uᵀ. Při úplném řešení se navíc střídají pivoty, FTRANy a další operace.

CSV obsahuje jednotlivé dávky a počty alokací. JSON obsahuje i výsledky pro čisté a neaktualizované seznamy a pro jednotkové a obecné pravé strany.
