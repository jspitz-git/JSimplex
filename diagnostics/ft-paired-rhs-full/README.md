# Bitové kontroly Float64 při přípravě páru pravých stran

Na celém medium.mps při FT/240 klesla doba přípravy v obou párech, průměrně o **6,145 s (5,91 %)**. To odpovídá 0,168 % průměrného času reference. U celého řešení se směr rozdílu mezi páry obrátil. Zrychlení celého řešení se neprokázalo.

## Měření

Referencí je aktuální přímý FT s aktivními sloupci L na `ae54aaa8480a4c3ae6074d29fee186a028235a92`. Pořadí bylo R1, K1, K2, R2. Každý běh měl vlastní zahřátý proces, CPU 2 na AArch64, Julia 1.13.0 s -O1 -g0, jedno vlákno Julie i BLAS, monitor BTRANu s refaktorizací při první výstraze. Žádná výstraha nevyvolala refaktorizaci. Běhy se nepřekrývaly. Zahřátí trvalo 26,01 až 29,14 s mimo čas řešení, kompilace během řešení do 0,014 s. Čas celého řešení zahrnuje přípravu i GC.

| Běh | Příprava (s) | µs na pár | Zbytek řešení (s) | Celkem (s) | GC (s) |
|---|---:|---:|---:|---:|---:|
| R1 | 103,719 | 599,91 | 3 551,213 | 3 654,932 | 144,605 |
| K1 | 97,919 | 566,36 | 3 540,741 | 3 638,660 | 144,736 |
| K2 | 97,886 | 566,17 | 3 587,049 | 3 684,934 | 141,573 |
| R2 | 104,375 | 603,70 | 3 556,468 | 3 660,843 | 143,990 |

| Rozdíl K − R | Příprava | Zbytek řešení | Celkem |
|---|---:|---:|---:|
| 1 | −5,800 s (−5,59 %) | −10,472 s | −16,272 s (−0,45 %) |
| 2 | −6,489 s (−6,22 %) | +30,581 s | +24,091 s (+0,66 %) |
| Průměr | −6,145 s (−5,91 %) | +10,054 s | +3,910 s (+0,11 %) |

Změny jsou počítány před zaokrouhlením, procenta v posledním řádku z poměru průměrů. Příprava zlevnila ve všech osmi úsecích obou párů o 3,63 až 9,23 %. Prvních sedm úseků má po 24 000 párech, poslední 4 891. Úseky téhož běhu nejsou nezávislá opakování. Celkové časy kandidáta se liší o 46,27 s, příprava jen o 0,034 s. Dva páry nestačí k určení příčiny rozdílu ve zbytku řešení ani k závěru o trvalém zrychlení či zpomalení celku.

## Rozsah a numerická shoda

Časovač v obou verzích pokrývá permutaci, škálování, zápis dvojic, kontroly a počty nenulových hodnot před rozhodnutím o průchodu L. Měří se celý kandidát z předchozího experimentu včetně výběru násobení nebo dělení před smyčkou a sdílení škály. Příspěvek samotné záměny predikátů nelze oddělit. Na tomto modelu všech 172 891 volání na běh násobilo a v obou bězích kandidáta všechna použila bitové kontroly.

Kontrola konečnosti vylučuje nekonečna i NaN, záporná nula dál brání řídkému průchodu a obě nuly se vynechávají v počtu nenulových položek. Původní smyčka zůstává pro audit, nepodporované typy a režimy. Vnější kontroly i tolerance zůstaly zachované. Samostatné testy s kontrolami mezí a s vypnutým i zapnutým auditem ověřily také dělení, výjimečné hodnoty, náhodné bitové vzory a volbu záložní cesty. Na prvních 960 pivotech dodatečný průchod ověřil bitovou shodu obou vektorů a shodu příznaků i počtů. Tento běh není součástí časovaného porovnání.

Všechny čtyři úplné běhy dosáhly OPTIMAL, 172 925 iterací, 744 refaktorizací a úspěšného certifikátu na původní úloze. Shodují se bity cíle, SHA-256 primárního řešení, všech 2 883 zaznamenaných bodů průběhu a numerické nastavení s uloženou referencí. Záznam není výpis každého pivotu.

## Práce a paměť

Při kontrole kandidáta jsem nenašel další průchody ani další trvale držené pole. Příprava v obou verzích zpracovala 59 381 488 642 dvojic hodnot v jediném průchodu na volání. Zápis míří do existujícího bufferu. Po zahřátí měla samotná příprava v testech nulové alokace včetně velikosti 343 462 řádků. Celkový objem alokací celého řešiče dosáhl 342,654 až 342,655 GB na běh. Instrumentace používá osm časových součtů a skalární čítače. Výsledky platí pro tento model a stroj. Prototyp zůstal beze změny.

## Ověření

Z kořene pracovní kopie FT na uvedeném commitu lze znovu ověřit uložená měření bez výpočtu řešení.

```sh
python3 -B diagnostics/ft-paired-rhs-full/run.py --verify
```

[Souhrn a úseky](results/summary.json) obsahují přesné časy. [Protokol](results/queue.log) zachycuje pořadí a [audit](results/audit.log) ověření dřívějších záznamů. Soubory *.started.json obsahují příkazy, nastavení a otisky. Skript vyžaduje také původní experiment [ft-paired-lower-next-screen](../ft-paired-lower-next-screen/kernel.jl) pro kontrolu shody kandidáta. Pro nové měření je třeba zkopírovat zdejší soubory .jl a run.py do samostatné prázdné složky a spustit tento nový run.py z kořene FT se stejným prostředím Julie.
