# Párová substituce U s jedinou kontrolou diagonály na celém medium.mps

Čtyři celé běhy na `medium.mps` při FT/240 proti přímému prototypu
`8f3466ec`. Sériově na jádře 2, ARM64, Julia 1.13.0, jedno vlákno Julie
a BLAS. Float64, dual steepest edge, native, legacy, automatické škálování,
presolve a refaktorizace při první výstraze monitoru BTRANu. Primární
a duální tolerance 10⁻⁷, nulová 10⁻¹². Obě varianty používají stejný
časovač kolem párové substituce U. Celkový čas je doba řešení bez zahřátí,
které trvalo 25,92–29,85 s. Čas kompilace vykázaný v měřeném řešení
byl 0,013–0,015 s.

| Pořadí | Párové U reference (s) | Párové U kandidát (s) | Rozdíl | Celý čas reference (s) | Celý čas kandidát (s) | Rozdíl |
|---|---:|---:|---:|---:|---:|---:|
| Reference → kandidát | 783,34 | 779,93 | −3,41 s (−0,44 %) | 4 315,05 | 4 335,11 | +20,06 s (+0,46 %) |
| Kandidát → reference | 789,77 | 734,75 | −55,02 s (−6,97 %) | 4 356,40 | 4 291,44 | −64,96 s (−1,49 %) |

Každý běh měřil 172 891 párových substitucí U s celkem
59 381 488 012 navštívenými aktivními sloupci. Čas na párové volání klesl
ze 4,531 na 4,511 ms a ze 4,568 na 4,250 ms. Velikost naměřené úspory
kolísá. Mezi oběma běhy kandidáta je rozdíl 45,18 s v párovém U.
Referenční časy celého řešení se liší o 41,35 s. Oba páry ukazují
zrychlení párového U, změna času celého řešení má opačná znaménka.

Kandidát používá existující fyzické indexy a hodnoty U bez dalších polí.
Společná kontrola platí pro neprázdný sloupec, diagonální fyzický index
na konci a stejnou mapu řádků. Při jiném uspořádání zůstává původní
logické hledání diagonály a původní průchod koeficienty. Na ověřené cestě
se u sloupce pouze s diagonálou vynechá příprava prázdné mimodiagonální
smyčky. Dělení, kontroly a pořadí aritmetiky jsou zachované. Tato varianta
nepoužívá optimalizaci dělení −1.

Podrobný průzkum na stejných stavech doložil nulové alokace uvnitř obou
jader. V plných bězích se celkový alokovaný objem změnil o −0,71 MB
a +0,43 MB z přibližně 342,64 GB. Špička RSS byla 4,00 → 4,36 GB
a 3,93 → 3,96 GB. Tento údaj je špička celého procesu a sám neurčuje
příčinu rozdílu. Kandidát nemá nové trvale držené pole ani další sken.

Všechny čtyři běhy skončily jako OPTIMAL a prošly původní certifikací.
Počty 172 925 iterací a 744 refaktorizací, všech 2 883 kontrolních bodů,
bity cíle, otisk primárního řešení, nastavení a údaje monitoru bez časů
vzorků souhlasí s archivem. Každý proces ověřil i 12 syntetických
případů včetně nekanonických sloupců a jiného mapování.
Zdroj, vstup a uložený audit reference byly ověřeny před měřením.
Obě časované reference jsou nové.

[Úplný souhrn](results/summary.json) · [Průběh fronty](results/queue.log) ·
[Předchozí sonda na stejných stavech](../ft-paired-upper-diagonal-screen/README.md)

Z kořene pracovní kopie spusťte
`python3 -B diagnostics/ft-paired-upper-diagonal-full/run.py`.
Pro nové měření nastavte `FT_PAIRED_UPPER_RESULTS` na nový adresář.
