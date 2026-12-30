# Samostatný FTRAN s již ověřenými diagonálami U

[Substituce U](reproduce/diagonal.jl) po permutaci a případném uložení
spike čte pole diagonál, které prototyp již udržuje pro párový FTRAN.
[Zapojení](reproduce/loader.jl) nahrazuje jediný výpočet v běžné fyzické
větvi samostatného FTRANu pro Float64. Příprava pravé strany, substituce L,
historie, práce se spike, výstupní permutace, párový FTRAN i aktualizace FT
zůstávají beze změny. Instalaci potvrzuje `single_upper_diagonal`.

## Podmínky a návrat k původnímu výpočtu

Po získání seznamu sloupců je nutné ověřit, že pole patří aktuálnímu
faktoru, U a pořadí, odpovídá stáří historie a je platné bez rozpracované
změny. Kontrolují se i rozměry, totožnost a úplnost aktivního seznamu,
příznaky bezpečnosti, prostředí výpočtu, nepřekrývání paměti
a délka ověřeného začátku. Ztráta slabého odkazu na vlastníka zamezí
použití pole. Při nesplnění podmínek, auditu adaptivního FTRANu nebo
počítání práce zůstane celá původní substituce. Varianta ověření L
`wrapper` používá původní výpočet.

Koncové sloupce řeší původní smyčka včetně odečítání všech koeficientů
a dosavadních pravidel pro nuly. Ve zbývajícím začátku jsou sloupce
s jedinou položkou na diagonále. Pro každý z nich se v původním zpětném
pořadí načte diagonála podle fyzického indexu a provede stejné dělení.
Pokud se načte nula, nekonečno nebo NaN, pokračuje původní smyčka
od tohoto sloupce včetně. Již hotové sloupce se neopakují. Primární
i duální tolerance jsou 10⁻⁷, nulová tolerance 10⁻¹².

## Výkon a paměť

Ve [dvou obrácených párech na medium.mps](../ft-single-diagonal-full/README.md)
při FT/240 klesla průměrná doba samostatné substituce U ze 181,42 na
104,71 s, samostatného FTRANu z 297,40 na 218,97 s a řešení z 3 670,08
na 3 588,20 s. Celková úspora byla 51,48 a 112,27 s. Mimo samostatný
FTRAN se čas změnil o +20,15 a −27,05 s. V obou bězích se pole použilo
38 853krát a původní smyčka 6 278krát. [Při přehrávání na stejných
stavech](../ft-single-diagonal-replay/README.md) klesl čas U o 42,52 %.
Výhoda se projevila na všech 605 měřených stavech s dostupným polem.

Kontrola kódu nezjistila zbytečný průchod, kopii, další řešení s bází
ani nové trvalé pole. Ověření dostupnosti má konstantní cenu na volání.
Pohled do seznamu nekopíruje sloupce. Délka počátečního úseku určuje
počet čtení z pole a kontrol diagonály. Při refaktorizaci ani aktualizaci
FT nepřibývá práce. Pomocná kopie a opakovaná substituce se provádějí
pouze v kontrolním vstupu pro prvních 2 400 pivotů.

[Samostatný test](cost.jl) obsahuje 343 462 sloupců, z nich 278 784
počátečních jednopoložkových a poté po jedné další položce na sloupec.
Ověřuje pořadí přímo z faktoru a obsah celého pole před měřením.
První pokus s odděleným objektem pořadí spustil záložní smyčku
a do tabulky nevstupuje. [Naměřené hodnoty](results/cost.txt)
jsou průměry z 32 dvojic v každém pořadí na ARM64 po zahřátí v µs.
Obnovení pravé strany a bitové porovnání výsledků jsou mimo měřený úsek.
Obě varianty ve všech třech případech alokovaly 0 B na volání.

| Vstup | Původní U | Integrovaná U |
|---|---:|---:|
| Řídký, přibližně 0,1 % nenul | 3 106,94 | 969,01 |
| Hustý | 3 052,16 | 979,30 |
| Řídký, neplatné pole | 3 023,46 | 3 000,78 |

Zjednodušený konec U má kratší sloupce než na medium.mps. Pro odhad
dopadu na řešič slouží dvojice celých běhů.

## Ověření

[Kontrola výpočetních definic](reproduce/compare-live.jl) porovnává
měřený a integrovaný kód včetně místa zapojení a zálohy.
[Cílené testy](reproduce/fixtures.jl) ověřují bity výstupu, zachování
pole, vlastnictví, stáří, chybné rozměry, neplatné diagonály, překryvy,
hranice úseků, obě znaménka nuly, subnormální a nekonečné hodnoty i NaN.
V běžném režimu prošlo 1 230 kontrol, při auditu a počítání práce po 1 231.

Na [prvních 2 400 pivotech](results/medium-prefix.toml) medium.mps
při FT/240 se výstup všech 47 samostatných substitucí U bitově shodoval
s původní smyčkou nad stejným vstupem. Pole bylo použitelné 34krát,
ve 13 případech se ověřila původní cesta. Počty uvádějí
`single_upper_checks` a `single_upper_prefix_uses` pouze v tomto testu.
Prošly všechny dosavadní kontroly párového FTRANu včetně 25 porovnání
po substituci U.

[Ověření měřených párů](reproduce/measured.py) překládá cesty podle
uloženého příkazu a používá [předchozí manifest](previous-prototype.json).
Všechny čtyři běhy měly stejný otisk 172 925 pivotů, 744 refaktorizací,
2 883 kontrolních bodů, shodné bity cíle, primární řešení a závěrečnou
certifikaci. Na základě shody výpočetních definic se přebírá certifikát
druhého úplného běhu kandidáta. [Záznam ověření](results/integration-verification.json)
obsahuje i nové výsledky pro afiro, sc50a, runtime.mps při FT/240
a FT/640, obě nastavení monitoru BTRANu a ověření vstupu pro medium.mps.

Ověření z kořene experimentální pracovní kopie

```sh
python3 -B diagnostics/ft-single-diagonal-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-single-diagonal-integrated/cost.jl
```
