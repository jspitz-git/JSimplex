# Ploché pole diagonál v párové substituci U

Párová substituce U v proloženém Float64 FTRANu používá jedno pole
konečných nenulových diagonál jednopoložkových sloupců v pořadí stabilních
fyzických řádků. Při zásahu do pole provede původní dělení ve stejném
pořadí. Vícepoložkové či nekanonické sloupce a neověřené stavy obslouží
původní párová substituce s jedinou kontrolou diagonály. Původní
dimenzionální kontroly, tolerance a rozhodování o přeskakování nul
v mimodiagonální aritmetice zůstaly zachované.

Platnost pole vyžaduje ověřený úplný seznam aktivních sloupců a shodu
faktoru, úložiště U, mapy řádků a stáří aktualizací. Před obnovou
znečištěného indexu se pole zneplatní. Pouze stávající certifikovaná
obnova může aktualizovat právě dotčené pozice z `f.support` a poslední
sloupec. Při jiné obnově se pole před dalším způsobilým použitím sestaví
znovu. Slabé odkazy políčka nesvazují životnost předchozích faktorů
s životností cache. Existující proložený režim zůstává podmínkou instalace.

Změna se načítá v [běžném vstupu](reproduce/direct-worker.jl),
[vstupu s monitorem BTRANu](reproduce/ft-monitor-worker.jl) i
[vstupu pro medium.mps](reproduce/medium-worker.jl).

## Výpočetní práce a výsledky

Při způsobilé párové substituci se čte existující seznam sloupců a jedno
pole o 8 bajtech na řádek. Přírůstková údržba závisí na počtu dotčených
sloupců. Plné sestavení po ztrátě ověření vyžaduje průchod sloupci a
obnovu pole. Jejich cena je součástí měřené údržby. V párové substituci
nevzniká další plný průchod ani řešení soustavy.

Na `medium.mps` při FT/240 zkrátilo měřené jádro párovou substituci U
o 272,29 s a 277,07 s ve dvou obrácených párech. Pole mělo 2,75 MB,
jeho údržba stála 20,28 s a 21,35 s. Po započtení údržby zůstala úspora
252,01 s a 255,72 s. Celé řešení zrychlilo o 6,60 % a 6,34 %.
[Páry a rozklad údržby](../ft-paired-upper-singleton-cache-full/README.md)

## Numerické ověření

Porovnání definic ověřuje shodu hlídačů, údržby a výpočtu s měřeným
kandidátem po odebrání časovačů a čítačů. Souhlasí i původní tělo párového
řešení a připojení k certifikované obnově seznamu U.

Prošly nové audity `afiro`, `sc50a` a `runtime.mps` přes běžný vstup,
oba režimy monitoru BTRANu a vstup s trajektorií. Nový běh
`medium.mps` při FT/240 zopakoval prvních 2 400 pivotů a všech 40
kontrolních bodů s aktivním polem. Certifikace celého `medium.mps`
vychází z měřeného kandidáta po kontrole shody výpočtů, nastavení,
vstupu a otisků uložených podkladů. V měřených bězích souhlasilo
172 925 iterací, 744 refaktorizací, všech 2 883 kontrolních bodů,
bity cíle i otisk primárního řešení.
[Záznam ověření](results/integration-verification.json)

Příkaz z kořene repozitáře ověří uložené audity a návaznost na předchozí
prototyp. Cesty z archivních záznamů se překládají podle polohy kopie.

```sh
python3 -B diagnostics/ft-paired-upper-singleton-cache-integrated/reproduce/audit.py
```
