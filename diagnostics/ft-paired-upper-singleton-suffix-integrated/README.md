# Obnova koncové části pole diagonál U

Párová substituce U v proloženém Float64 FTRANu používá ploché pole
ověřených konečných nenulových diagonál jednopoložkových sloupců.
Pokud ověřená obnova podle `f.support` neprojde svým limitem práce,
může pole navázat na stávající položky před prvním změněným sloupcem.

Dílčí obnova vyžaduje stejný faktor, úložiště U a pořadí, bezprostředně
předchozí stáří pole, ověřený začátek úplného seznamu a potvrzení
dokončené aktualizace a hodnot U. Nejprve proběhne původní kontrola
diagonál a obnova seznamu. Teprve pokud zveřejní úplný ověřený seznam,
přepíše se koncová část pole a aktivuje se pro nové stáří. Při ztrátě
ověření zůstává původní plné sestavení a původní substituce. Kontroly,
tolerance a aritmetika substituce zůstávají zachované.

Změna se načítá v [běžném vstupu](reproduce/direct-worker.jl),
[vstupu s monitorem BTRANu](reproduce/ft-monitor-worker.jl) i
[vstupu pro medium.mps](reproduce/medium-worker.jl).

## Výsledky na medium.mps při FT/240

Čtyři běhy proběhly postupně na jádře 2 s jedním vláknem Julie a BLAS.
Časy celého řešení jsou měřené po samostatném zahřátí každého procesu.
Čas údržby obsahuje přípravu, plné sestavení, zneplatnění a dílčí obnovu
pole. Čas obnovy seznamu U a vlastní substituce do údržby pole nevstupuje.

| Pořadí | Plná sestavení R → K | Údržba R → K (s) | Celé řešení R → K (s) |
|---|---:|---:|---:|
| Reference, kandidát | 7 381 → 801 | 20,89 → 2,68 | 4 025,32 → 3 947,00 |
| Kandidát, reference | 7 392 → 794 | 20,83 → 2,75 | 3 986,92 → 3 950,55 |

Oba běhy kandidáta provedly 6 584 koncových obnov a v každém z nich
zpracovaly celkem 224 282 sloupců. Počítaná práce plných a koncových obnov klesla asi o 89 %.
Ověření konce přidá několik kontrol metadat pouze při odmítnutí
rychlé obnovy podle `f.support`. Používá stejné pole o 2,75 MB a nepřidává
další řešení soustav, kopírování ani plné průchody v běžné cestě.
Objem alokací celého řešení se v obou párech lišil o méně než 1 MB
z přibližně 343 GB a naměřená špička RSS kolísala oběma směry.
Úspora přímo v údržbě byla 18,21 s a 18,07 s. Celé časy se lišily
o 78,32 s a 36,37 s ve prospěch kandidáta, se znatelným rozptylem
mimo údržbu.
[Podrobnosti obou párů](../ft-paired-upper-singleton-suffix-full/results/summary.json)

## Ověření

Srovnání definic ověřuje, že integrovaná podmínka a výpočet odpovídají
měřenému kandidátovi po odebrání časovačů a čítačů. Čerstvé audity
ověřují běžný vstup na `afiro`, `sc50a` a `runtime.mps`, oba režimy
monitoru při FT/640, vstup s trajektorií a prvních 2 400 pivotů
`medium.mps`. U každé dílčí obnovy v krátkém běhu porovná testovací
vstup celé pole bitově s úplným sestavením. Běžné vstupy tento kontrolní
přepočet neprovádějí.

Certifikace celého `medium.mps` je převzata z měřených běhů po ověření
zdrojů, nastavení a vstupu. Všechny čtyři běhy skončily jako `OPTIMAL`
se shodnými 172 925 iteracemi, 744 refaktorizacemi, bity cíle, otiskem
primárního řešení a 2 883 kontrolními body trajektorie.
[Záznam ověření](results/integration-verification.json)

Příkaz z kořene repozitáře ověří začlenění a uložené audity.

```sh
python3 -B diagnostics/ft-paired-upper-singleton-suffix-integrated/reproduce/audit.py
```
