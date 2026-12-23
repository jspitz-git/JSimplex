# Permutace fixed mezi L a U v párovém FTRANu

[Nová smyčka](reproduce/fixed.jl) před průchodem načte adresy proložených
vektorů L a U, zdrojového a cílového pořadí, inverzní mapy a pole spike.
Všech šest polí zůstává po celou dobu práce s ukazateli pod ochranou
`GC.@preserve`. Každý průchod zpracuje jeden řádek podle změřené
varianty 3 s šířkou 1. Příprava pravých stran před L se nemění.

## Kontroly a záložní cesta

[Zapojení do prototypu](reproduce/loader.jl) mění jedinou volanou funkci
uvnitř podmínky [předchozí verze](../ft-paired-permutation-integrated/reproduce/loader.jl).
Stávající kontroly vyžadují běžnou skalární proloženou větev Float64 na ARM64,
ověřené typy a délky vektorů a map, nepřekrývající se buffery a připravený
nezveřejněný spike. Při auditu adaptivního FTRANu i při nesplnění kterékoli
podmínky se použije původní postup.

Před čtením zdroje a před zápisem do cíle se kontroluje příslušný nepřímý
index. Ověřený cílový index je platný i pro stejně dlouhou inverzní mapu.
Po zápisu první složky do spike se kontroluje inverze pro každý řádek.
Při nesouladu se spike znovu načte z dokončeného výstupu, takže u opakovaných
cílů platí poslední zápis. Původní redukce SIMD zachovává znaménka nul,
kontroly konečnosti i počty nenulových hodnot. Závěrečná kontrola směru
a spike před zveřejněním zůstala zachovaná. Primární i duální tolerance
jsou 10⁻⁷ a nulová tolerance 10⁻¹².

## Práce a paměť

Smyčka při každém způsobilém párovém FTRANu prochází řádky jednou
ve stejném pořadí. Kontrola kódu nezjistila zbytečný průchod, kopii,
další řešení s bází ani nové uložené pole. Při aktualizaci a refaktorizaci
se nic nepřidává. Změna nevyžaduje správu ukazatelů mezi voláními.

[Samostatné měření](cost.jl) porovnalo obě úplné větve včetně kontrol
a zápisu spike na ARM64 po zahřátí pro 343 462 řádků, 64 párů v každém
pořadí. Shoda výsledků se ověřovala mimo měřený úsek. [Obě smyčky](results/cost.txt)
alokovaly 0 B. Průměry obou pořadí jsou v µs na volání.

| Hustota každé pravé strany | fused | fixed |
|---|---:|---:|
| 0,1 % | 394,82 | 316,70 |
| 100 % | 404,14 | 324,76 |

V [původních dvou obrácených párech](../ft-paired-permutation-fixed-full/README.md)
na celém medium.mps při FT/240 klesla průměrná doba permutace se spike
ze 75,47 na 64,59 s a párového FTRANu z 555,67 na 552,12 s.
Celé řešení trvalo o 14,38 a 2,90 s déle. V následném srovnání
720 shodných cyklů v jednom procesu ušetřila permutace 9,97 s
a párový FTRAN 10,69 s. Součet úplných cyklů vzrostl o 12,29 s
včetně GC. Čas GC přiřazený kandidátovi byl vyšší o 22,61 s,
přičemž obě varianty sdílely haldu. Zrychlení celého řešení zůstává nejisté.

## Ověření

[Porovnání výpočetních definic](reproduce/compare-live.jl) ověřuje specializaci
změřené smyčky pro jeden řádek a místo jejího použití včetně obou záloh.
[Cílené testy](reproduce/fixtures.jl) porovnávají bity obou složek a spike,
příznaky, počty, chyby indexů, opakované cíle, neplatné inverze, překryvy
a návrat na původní cestu. Položka `paired_permutation_fixed` ve výsledku
potvrzuje instalaci podpory. Původní příznak `paired_permutation_fused`
i počitadla kontrol a sloučených zápisů zůstávají dostupné.

[Ověřovač měření](reproduce/measured.py) ověřuje zdroje, vstup, nastavení,
příkazy, průběh a výsledky obou párů proti [předchozímu manifestu](previous-prototype.json).
Po ověření shody výpočetních definic používáme certifikát druhého úplného
běhu fixed na medium.mps. V novém běhu prvních 2 400 pivotů při FT/240
kontrolujeme každou permutaci se spike proti skalárnímu výpočtu před U.
Tyto dodatečné kontroly jsou pouze ve vstupu pro omezený běh.

[Záznam ověření](results/integration-verification.json) zahrnuje také afiro,
sc50a, runtime.mps při FT/240 a FT/640, pasivní monitor i refaktorizaci
při výstraze BTRANu. Uložené výsledky a samostatné měření smyčky lze
ověřit z kořene pracovní kopie.

```sh
python3 -B diagnostics/ft-paired-permutation-fixed-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-paired-permutation-fixed-integrated/cost.jl
```
