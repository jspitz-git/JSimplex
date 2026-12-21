# Post_guard při přípravě pravých stran v párovém FTRANu

[Nová příprava](reproduce/post-guard.jl) vybírá smyčku pro řídké
pravé strany. Na ARM64 při násobícím škálování vyžaduje původní
[podmínky fixed](../ft-paired-rhs-fixed-integrated/reproduce/fixed.jl)
a nejméně 32 768 řádků. V každém z 32 rovnoměrně rozložených úseků
zkontroluje prvních 32 pozic obou vstupů. Pozice se počítá jednou,
pokud je alespoň jedna složka nenulová. Po 21. takové pozici
se výběr ukončí a použije se dosavadní příprava.

## Zachování výsledku

Vzorek rozhoduje jen o výběru smyčky. Obě smyčky zpracují všechny řádky
podle původní permutace. Index se ověří ještě před čtením škály a obou
hodnot. Obě násobení proběhnou i pro nulové vstupy. Pokud oba výsledky
jsou nuly, smyčka zapíše obě hodnoty a odděleně zaznamená jejich znaménka.
Taková dvojice nepřispívá k počtům nenulových položek. Záporná nula
nadále brání příslušnému řídkému průchodu. U ostatních dvojic původní
SIMD redukce kontroluje obě složky včetně konečnosti, znamének a počtů.

[Zapojení](reproduce/loader.jl) nahrazuje jediné volání uvnitř dosavadní
proložené větve Float64. Při hustším vzorku a na krátkých vektorech
zůstává fixed. Při dělení, mimo ARM64, pro odlišné typy či rozměry a při
auditu adaptivního FTRANu platí dřívější pravidla včetně záložní smyčky.
Vnější kontroly rozměrů, aliasů, platnosti faktoru a aritmetického prostředí
jsou beze změny. Tolerance primární a duální přípustnosti zůstávají
10⁻⁷ a nulová tolerance 10⁻¹².

## Práce a paměť

Při každé způsobilé přípravě přibývá nejvýše 1 024 dvojic čtení
(16 KiB užitečných dat). V hustém případě stačí první blok.
Výběr se neopírá o uložený stav předchozího pivotu. Při návratu přes
`fixed.prepare!` se může zopakovat konstantně drahá kontrola způsobilosti.
Nenašel jsem zbytečný průchod celým vektorem, kopii, další řešení soustavy
ani trvale držené pole. Při aktualizaci a refaktorizaci nic nepřibývá.
Dodatečné kopie pro kontrolu shody vznikají pouze v ověřovacím běhu.

[Samostatné měření](cost.jl) na 343 462 řádcích s částečnou permutací,
po zahřátí na ARM64, použilo 64 párů v každém pořadí při každé hustotě.
Přípravy kontroluje bitově mimo měření. Obě varianty alokovaly nula bajtů.
[Průměry obou pořadí](results/cost.txt) jsou v µs na přípravu.

| Hustota každé strany | fixed | post_guard |
|---|---:|---:|
| 0,1 % | 395,07 | 324,51 |
| 100 % | 357,83 | 342,19 |

U hustého vstupu pracuje dále fixed, rozdíl času zahrnuje rozptyl měření.
V [dřívějších samostatných procesech](../ft-paired-rhs-post-guard-full/README.md)
na celém medium.mps při FT/240 klesla průměrná doba přípravy ze 70,00 na
58,37 s, celková doba řešení naopak vzrostla v průměru o 39,88 s.
Při následném střídání v jednom procesu na 720 stejných úplných cyklech
ušetřila příprava 13,39 s a párový FTRAN včetně přípravy 12,70 s.
U následujícího BTRANu vyšel rozdíl −1,84 µs na volání s intervalem
−7,61 až +3,85 µs. Zrychlení celého řešení z toho nelze spolehlivě určit.

## Ověření

[Kontrola definic](reproduce/compare-live.jl) porovnává výběr, smyčku
měřené větve po specializaci na `Val(false)`, zálohu a místo volání.
[Cílené testy](reproduce/fixtures.jl) ověřují hranici počtu řádků
a hustoty, hodnoty mimo vzorek, znaménka nul po škálování, podtečení,
přetečení, NaN, nekonečna, neplatné indexy, dělení, pohledy a různé délky.
[Ověření měřených párů](reproduce/measured.py) přebírá certifikaci celého
medium.mps po porovnání zdrojů, nastavení, vstupu, výsledků a průběhu
s [archivovanou referencí](previous-prototype.json).

Položka `paired_rhs_post_guard` potvrzuje instalaci podpory.
Na prvních 2 400 pivotech medium.mps se navíc porovnávají oba vektory
včetně příznaků a počtů proti fixed, SIMD a původní skalární přípravě.
Na tomto úseku se nová smyčka použila 2 399krát a jednou se použilo fixed.
Počet všech porovnání je v `paired_rhs_post_guard_checks`, počet výběrů
nové větve při nich v `paired_rhs_post_guard_prefix_uses`.
[Záznam ověření](results/integration-verification.json) obsahuje také
kontroly substitucí L a U, audity afiro, sc50a a runtime.mps, běžný režim
a oba režimy monitoru BTRANu.

Z kořene pracovní kopie lze ověřit uložené podklady a zopakovat měření jádra.

```sh
python3 -B diagnostics/ft-paired-rhs-post-guard-integrated/reproduce/audit.py
taskset -c 2 julia --startup-file=no -O1 -g0 diagnostics/ft-paired-rhs-post-guard-integrated/cost.jl
```
