# Aktuální prototyp přímého FT

Aktuální experimentální verze je v
[ft-single-diagonal-integrated](ft-single-diagonal-integrated/README.md).

Samostatný FTRAN nyní používá existující pole diagonál U z párového
FTRANu. Po zpracování koncových sloupců původní smyčkou dělí na začátku
U přímo z pole. To je možné jen u ověřeného souvislého úseku sloupců
s jedinou položkou na diagonále. Pořadí operací zůstává stejné.
Samostatné volání pole nevytváří, neupravuje ani neprodlužuje jeho platnost.

Při neplatném poli, chybějícím vlastníkovi, jiném pořadí nebo stáří,
nevyhovujícím seznamu sloupců, v auditním režimu adaptivního FTRANu
nebo při počítání práce se použije původní smyčka. Nulová nebo nekonečná
diagonála či NaN vrátí zbývající sloupce původní smyčce bez opakování
již provedených eliminací. Položka `single_upper_diagonal` potvrzuje
instalaci. Pouze ověřovací vstup pro prefix medium.mps plní čítače
`single_upper_checks` a `single_upper_prefix_uses`.

V párovém FTRANu na ARM64 může substituce U převzít pracovní vektor po L
a přehrání historie. Varianta `reuse8` ověřuje po osmicích zdrojové
a cílové indexy, inverzní mapu a obě složky vektoru. První složku
ukládá přímo do spike. Do pracovního vektoru zapíše pouze rozdíly
v pořadí a až po ověření celé inverze.

Při více než 1 024 rozdílech, neplatné inverzi nebo překryvu zdroje
s mapami pokračuje `fixed` s původním vstupem. Zůstává i původní
záložní uložení spike a nesloučená smyčka pro audit adaptivního
FTRANu nebo nesplněné podmínky sloučení. Položka `paired_permutation_reuse8`
potvrzuje instalaci. Počet skutečných převzetí při ověřování prefixu
uvádí `paired_permutation_reuse8_prefix_uses`.

Při přípravě pravých stran párového FTRANu používá prototyp na ARM64
variantu `post_guard`. Pro způsobilé vektory od 32 768 řádků ji vybere,
pokud je ve vzorku 1 024 dvojic nejvýše 20 dvojic s nenulovou složkou.
Po obou násobeních u dvojice nul uloží obě hodnoty a zvlášť zkontroluje
jejich znaménka. Ostatní dvojice projdou původní redukcí SIMD.
Při hustším vzorku nebo nesplnění podmínek pokračuje dosavadní příprava
včetně záložních cest. Položka `paired_rhs_post_guard` potvrzuje instalaci.

Při násobícím škálování na ARM64 načte varianta `fixed` před smyčkou
ukazatele na obě pravé strany, škálu, permutaci a proložený výstup.
Všechny zůstávají uvnitř `GC.@preserve`. Společný rozsah indexů
pokrývá čtení permutace a zápis výsledku. Položka `paired_rhs_fixed`
potvrzuje instalaci podpory.

Na ARM64 párový FTRAN při násobícím škálování vyhodnocuje
bitové kontroly obou pravých stran současně pomocí SIMD. U stejně
dlouhých vektorů Float64 ověří každý index z permutace jednou
pro škálu a obě pravé strany. Na ostatních architekturách, při
dělení a při nesplnění podmínek pokračuje dosavadní příprava.
Položka `paired_rhs_simd` potvrzuje instalaci podpory.

Při přípravě obou pravých stran před substitucí L používá běžný
proložený párový FTRAN bitové kontroly Float64. Způsob škálování
zvolí před smyčkou a škálu načte společně. Nekonečna, NaN a záporná
nula nadále brání řídkému průchodu, obě nuly jsou vynechány v počtu
nenulových hodnot. Pro audit adaptivního FTRANu, jiné typy vektorů
a ostatní režimy zůstává původní smyčka. Položka `paired_rhs_bits`
potvrzuje instalaci podpory. Kontroly ani tolerance se nezměnily.

V párovém FTRANu používá prototyp seznam sloupců L s položkami pod
diagonálou. Po změně ověření faktoru se sestaví při prvním způsobilém
volání. Počet mimodiagonálních položek nesmí překročit menší z hodnot
⌊n/8⌋ a 65 536. Při vyšším zaplnění, bez platného ověření polí L,
při auditu nebo mimo běžnou skalární proloženou cestu zůstává původní
výpočet. Úloha Julie má vlastní buffer. Pořadí operací včetně explicitních
nul, kontroly a tolerance se nemění. Položka `paired_lower_index`
potvrzuje instalaci podpory seznamu.

V sestupné části párové substituce U načítá prototyp indexy a koeficienty
téhož sloupce po čtveřicích. Zbytek zpracuje po dvou a po jednom.
Pořadí operací, kontrola diagonály a společné mapy i původní záložní
průchod se nemění. Na ARM64 navíc přednačítá začátky neprázdných polí
indexů a hodnot o 16 pozic dopředu ve směru sestupného průchodu.
Přednačtení se zastaví před úsekem odložených dělení.
Položka `paired_upper_lookahead` potvrzuje instalaci této verze.

Při dělení s výstupem se v párové substituci U automaticky zapíná
přímé indexování souvislých úseků nejméně osmi sloupců. Přepínač
sleduje posledních 16 párových volání včetně nulových délek.
Při průměru alespoň 4 096 odložených dělení se zapne, pod 2 048 se
vypne. Při vypnutí se evidence přestane udržovat a při opětovném
použití se obnoví z obou permutací. Krátké úseky, prvních 15 volání
a vypnutý režim používají původní smyčku. Počty přechodů jsou
v sekci `adaptive_spans` uloženého výsledku.

Párový FTRAN může odložit dělení v ověřeném počátečním úseku
jednopoložkových sloupců U až k výstupní permutaci. V sestupné
substituci nejdřív proběhnou všechny ostatní sloupce. Hranice
se posouvá podle ověřené rotace FT i po výměně s pracovním řádkem.
Stávající obnova zkontroluje dotčené diagonály a poslední sloupec.
Při ztrátě potvrzení rotace se použije konzervativní hranice.
Neplatná cache, prázdný úsek a průběžný audit používají původní
substituci a výstup.

Párová substituce U používá ploché pole konečných nenulových
diagonál jednopoložkových sloupců podle stabilního fyzického řádku.
Položky se přírůstkově obnovují po ověřené obnově podle `f.support`
a posledního sloupce. Při překročení limitu této obnovy může pole
využít svůj ověřený začátek a přepočítat pouze koncovou část U.
Před zveřejněním pole musí projít původní obnova a kontroly seznamu
sloupců. Při ztrátě ověření se pole plně sestaví před jeho dalším
způsobilým použitím. Záložní substituce s jedinou kontrolou diagonály
zůstává dostupná.

Párový FTRAN používá jednu kontrolu fyzické pozice diagonály U.
Má-li platná diagonála společnou mapu řádků, stejná informace určí
hodnotu pro dělení i konec mimodiagonální smyčky. U sloupce pouze
s diagonálou odpadá příprava prázdné smyčky. Pro jinou mapu nebo
nekanonický sloupec zůstává původní hledání a záložní průchod.

Po úspěšné refaktorizaci Float64 stejné dimenze lze převzít buffer
úplného seznamu aktivních sloupců U. Převzatý seznam se vyprázdní.
Při první certifikované obnově se indexy zapisují přímo do vlastněné
kapacity a současně se ověří diagonály a uloží jejich znaménka.
Při odmítnutí kandidáta pokračuje původní obnova.

Po refaktorizaci může první úplná obnova seznamu U současně
vyplnit už vlastněné pole znamének diagonál. Znaménka se
zpřístupní až při jejich původním prvním použití. Pokud kontrola
diagonál selže nebo se připravená znaménka znovu zneplatní,
použije se původní obnova. Tolerance i kontroly zůstávají stejné.

V řídkém jednotkovém BTRANu Float64 se před substitucí Uᵀ
inicializují jen dosažené hodnoty. Znaménkové nuly doplní čtení
koeficientů a společné zachycení řádku pro FT s permutací pro
historii. Původní záložní cesty dostanou úplný vektor se správnými
znaménky nul.

Po jedné ověřené dokončené aktualizaci s původně plným seznamem
ověří obnova seznamu U sloupce z `f.support` a poslední sloupec.
Diagonály nejprve zkontroluje a pak doplní jejich znaménka.
V ostatních případech provede původní obnovu, včetně případů
s novým jednotkovým sloupcem, neplatnou diagonálou,
částečným seznamem nebo neověřenou cache.

Řídký jednotkový BTRAN Float64 používá bajtové pole znamének
diagonál U ve fyzickém pořadí řádků a koeficienty čte jen z dosažených
aktivních sloupců. Řídkou větev používá při nejvýše 128 dosažených
identitách a nejvýše
jedné na 64 aktivních sloupců. Po refaktorizaci se vazba na původní
pořadí zneplatní a při prvním použití se obsah pole obnoví. Při
stejné dimenzi se znovu použije buffer. Aktualizace doplní znaménka
v existující obnově seznamu U. Podmínky ověřené cache a
aritmetického prostředí, pořadí aritmetiky, kontrola konečnosti
i záložní průchody odpovídají předchozímu prototypu.

Při aktualizaci Float64 použije již ověřené diagonály U a seznam
dotčených sloupců k vyhledání začátku eliminace. U prázdného řádku stačí
kontrola aktuálního spike. Při zneplatnění cache nebo nevhodném
aritmetickém prostředí proběhne původní průchod, stejně jako u Float32.

Při předání výsledku pro steepest edge uchovává spike pivotového FTRANu
od prvního pivotu. Využívá dva stávající sloty. Aktualizace nadále
ověřuje identitu a přesnou shodu směru. Změněný směr se obslouží
původní rekonstrukcí.

Historie samostatného i společného FTRANu zapisuje hodnotu do cílového řádku
jednou na skupinu sousedních eliminací. Zpětný průchod BTRANu používá stejné
hranice skupin pro sdílené načtení řádku. Operace, která čte ze svého cíle,
tvoří samostatnou skupinu. Pořadí, koeficienty, kontroly konečnosti, záložní
průchody a tolerance odpovídají předchozímu prototypu. Index roste
přírůstkově pro aktivní cache řádků a reset jej zneplatní.

Základ v [ft-btran-history-integrated](ft-btran-history-integrated/README.md)
obsahuje i společný průchod pro zachycení řádku FT a permutaci do souřadnic
historie. Prototyp používá skalární proložený společný FTRAN, lokální
incidenci, přesnou cache U, připravený spike, spojené sestavení reprezentací,
přesné využití a řídkou větev BTRANu a adaptivní FTRAN. Proloženou cestu
volí `FT_PAIR_LAYOUT=interleaved`.

Běžný vstup je
[reproduce/direct-worker.jl](ft-single-diagonal-integrated/reproduce/direct-worker.jl).
Vstup pro ověření `medium.mps` je
[reproduce/medium-worker.jl](ft-single-diagonal-integrated/reproduce/medium-worker.jl).
Přesné zdroje, konfigurace, audity a hashe jsou v
[current-direct-ft.json](current-direct-ft.json).

## Ověřená konfigurace

Float64, dual/steepest_edge, přímý FT, legacy, presolve, scaling=auto,
jedno vlákno Julie a BLAS. Tři doplňkové volby presolve a row adapter
jsou vypnuté. Výchozí interval refaktorizace je 240. Hodnotu 640 zvolí
`FT_REFACTOR_INTERVAL=640`.

Běžný vstup vyřešil `runtime.mps` při FT/240 po 30 440 iteracích
a 131 refaktorizacích. Ověřený audit při FT/640 zopakoval
31 945 iterací a 53 refaktorizací. Původní certifikací prošly i
audity `afiro` a `sc50a` při FT/240. Oba režimy monitoru
korekcí byly ověřeny na `runtime.mps` při FT/640.
Primární a duální tolerance jsou 10⁻⁷ a nulová 10⁻¹².

`medium.mps` při FT/240 s refaktorizací při první výstraze BTRANu
zopakovalo v měřených párech 172 925 iterací, 744 refaktorizací,
bitově shodný cíl, otisk primárního řešení a shodu všech 2 883
kontrolních bodů. Ověření přebírá certifikaci této měřené větve
po porovnání výpočetních definic a ověření vstupního programu.
Využití pole diagonál v samostatném FTRANu zkrátilo průměrnou dobu
substituce U ze 181,42 na 104,71 s a celého samostatného FTRANu
z 297,40 na 218,97 s. Celé řešení bylo v jednotlivých párech kratší
o 51,48 a 112,27 s. Mimo samostatný FTRAN se čas změnil o +20,15
a −27,05 s. Přesná velikost celkové úspory proto závisí i na rozptylu
ostatních částí. V obou bězích kandidát využil pole ve 38 853
ze 45 131 samostatných volání.

Po integraci se na prvních 2 400 pivotech všech 47 výsledků samostatné
substituce U bitově shodovalo s původní smyčkou. Pole bylo použitelné
34krát. Ověřily se také všechny přípravy pravých stran,
substituce L a permutace před U v párovém FTRANu včetně spike, příznaků
a počtů. Výstupní a pracovní vektory po párové substituci U se navíc
porovnaly 25krát.

[Ověření vstupů a certifikace](ft-single-diagonal-integrated/results/integration-verification.json)
· [Měřené páry na medium.mps](ft-single-diagonal-full/README.md)

## Navazující měření

Při shodných zdrojích, vstupu a nastavení lze převzít audit s hashem
v aktuálním manifestu. Výkonnostní srovnání použije čerstvá měření v obrácených
párech. Předchozí manifest je v
[archivované referenci](ft-single-diagonal-integrated/previous-prototype.json).

## Monitor korekcí BTRANu

Diagnostiku zapnete použitím
[`reproduce/ft-monitor-worker.jl`](ft-single-diagonal-integrated/reproduce/ft-monitor-worker.jl)
se stejnými argumenty a nastavením jako pro běžný vstup. Výchozí režim
`passive` pouze pozoruje. Volba `FT_BTRAN_MONITOR_MODE=refactor`
refaktorizuje při první výstraze v každém cyklu. Výsledný TOML obsahuje
sekci `btran_monitor` se souhrny po cyklech a v režimu `refactor`
také seznam `btran_alarm_refactorizations` se skutečnými zásahy.
Aktuální manifest uvádí cestu v položce `monitor_entrypoint.path`.
[Popis monitoru](ft-ftran-history-integrated/README.md#monitor-korekcí-btranu)

## Ověření uložených auditů na experimentální větvi

Příkaz z kořene repozitáře ověří výchozí commit, chráněné zdroje
a uložené běhy aktuálního i předchozího prototypu. Ověří také podklady
dvou obrácených párů na `medium.mps` při FT/240.

```sh
python3 -B diagnostics/ft-single-diagonal-integrated/reproduce/audit.py
```

Kopii repozitáře můžete umístit na libovolnou cestu. Ověřovací skript
při čtení podkladů překládá archivované absolutní cesty na soubory v této
kopii. Původní záznamy a jejich nastavení porovnává v uložené podobě.

Větev zahrnuje podklady, jejichž kontrolní součty čte zděděný audit,
včetně vstupů a snímků stavů.
