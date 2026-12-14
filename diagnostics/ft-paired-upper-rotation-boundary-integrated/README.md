# Sloučení dělení U s výstupní permutací

Párový Float64 FTRAN nejprve provede sestupnou substituci za
ověřeným počátečním úsekem jednopoložkových sloupců U. Po těchto
sloupcích už zbývají pouze nezávislá dělení, která lze provést
při výstupní permutaci. Původní hodnoty dostanou výstupní i oba
pracovní vektory. Vstupní spike se nadále zachycuje před substitucí.
Neověřený stav, prázdný úsek a průběžný audit použijí původní
substituci a výstup. Původní kontroly, tolerance a záložní cesta
mají stejné podmínky.

Hranice je vázaná na stejného vlastníka, úložiště, pořadí a stáří
jako pole diagonál. Plné sestavení ji najde ve stávajícím průchodu
polem. Po potvrzené rotaci bez výměn řádků se použije zachovaný
úsek po posunu. Přepočet dotčených diagonál může hranici snížit.
Přírůstková obnova může ověřit nejvýše 64 dalších položek z pole.
Při výměně řádků nebo neověřené rotaci se hranice omezí prvním
dotčeným sloupcem.

Změna se načítá v [běžném vstupu](reproduce/direct-worker.jl),
[vstupu s monitorem BTRANu](reproduce/ft-monitor-worker.jl) i
[vstupu pro medium.mps](reproduce/medium-worker.jl).

## Výsledky na medium.mps při FT/240

| Pořadí | Substituce U s výstupem R → K (s) | Údržba pole a hranice R → K (s) | Celé řešení R → K (s) |
|---|---:|---:|---:|
| Reference, kandidát | 584,422 → 572,045 | 2,673 → 2,810 | 3 984,503 → 3 902,263 |
| Kandidát, reference | 589,676 → 577,285 | 2,707 → 2,845 | 3 901,646 → 3 897,671 |

Čistá úspora měřené substituce, výstupu a údržby byla 12,24 s
a 12,25 s. Úspora celého řešení kolísala od 3,98 s do 82,24 s.
Kandidát sloučil přibližně 28,3 % návštěv sloupců. Při prodloužení
hranice přečetl průměrně 47,8 položky na přírůstkovou obnovu.
Plné sestavení počítá hranici při existujícím průchodu, bez další
alokace pole. Kontrola výpočetní práce nenašla další plný průchod,
řešení soustavy ani dodatečný buffer. Kandidát uchovává hranici
jako celé číslo a zapisuje přímo do vlastněných pracovních vektorů.
Objem alokací celého řešení se v rámci páru lišil o méně než 1 MB
z přibližně 343 GB.
[Celé měřené běhy](../ft-paired-upper-rotation-boundary-full/README.md)

## Numerické ověření

Porovnání definic ověřuje, že integrovaná údržba hranice,
sloučený výstup a záložní cesta odpovídají výpočetnímu kódu
měřeného kandidáta. Čerstvé audity ověřují běžný vstup na
`afiro`, `sc50a` a `runtime.mps`, oba režimy monitoru BTRANu,
vstup s trajektorií a prvních 2 400 pivotů `medium.mps`.
Krátký běh porovnává v 25 stavech obě řešení a oba pracovní
vektory bitově se stávající substitucí a nezávisle ověřuje
publikovanou hranici a pole diagonál.

Certifikace celého `medium.mps` se přebírá z ověřených měřených
běhů po kontrole výpočetních definic, nastavení, vstupu a otisků
podkladů. Všechny čtyři běhy skončily jako `OPTIMAL` se shodnými
172 925 iteracemi, 744 refaktorizacemi, bity cíle, otiskem primárního
řešení a 2 883 kontrolními body trajektorie.
[Záznam ověření](results/integration-verification.json)

Příkaz z kořene repozitáře ověří začlenění a uložené audity.

```sh
python3 -B diagnostics/ft-paired-upper-rotation-boundary-integrated/reproduce/audit.py
```
