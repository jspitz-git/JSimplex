# Integrace společného průchodu BTRANu do přímého FT

Přímý FT načítá sloučený průchod ve svém běžném vstupním bodě. Jednotkový Float64 BTRAN použije sdílené čtení při splnění původních podmínek zachycení a kontrole rozměrů a vlastnictví vektorů. Výpočty Uᵀ a Lᵀ, přehrání historie a původní kontrola konečnosti zůstaly zachované. Audit má vlastní vstup do původního výpočtu.

| Pár | Pořadí | Čas původního řešení (s) | Čas po integraci (s) | Změna |
|---|---|---:|---:|---:|
| 1 | R-C | 98.2974 | 99.8039 | +1.53 % |
| 2 | C-R | 96.3227 | 97.4185 | +1.14 % |

Čtyři nové úplné běhy jsou bez vnitřních stopek. Načtení vstupu a zahřátí jsou mimo měřený čas, GC a opětovná kompilace uvnitř. Rozpad BTRANu pochází z dřívějšího experimentu, který použil instrumentaci a zaznamenal změnu -5.46 % a -4.91 %. Integrační páry měří pouze celé řešení.

| Běh | Zahřátí (s) | GC (s) | JIT (ms) | Alokace | Alokované bajty | Max RSS MiB |
|---|---:|---:|---:|---:|---:|---:|
| reference-1 | 29.425 | 3.207 | 3.720 | 207,539,487 | 15,963,285,608 | 2543.5 |
| candidate-1 | 29.019 | 2.918 | 4.309 | 207,539,482 | 15,962,922,568 | 2622.9 |
| candidate-2 | 28.236 | 3.105 | 3.579 | 207,539,485 | 15,963,372,312 | 2552.8 |
| reference-2 | 29.098 | 2.932 | 3.286 | 207,539,487 | 15,963,109,912 | 2575.2 |

Kontrola 14 uložených faktorů ověřila 190 tvrzení včetně aliasu výstupu na spike, líné synchronizace historie a vypnutého režimu zachycení. Nové kandidátní audity afiro, sc50a i runtime se shodují s ověřeným experimentem ve výsledcích jednotkových BTRANů, pivotech, kontrolách reziduí, vzorkovaných stavech a konečném řešení. Všechny čtyři časované běhy runtime dosáhly OPTIMAL s 29 944 iteracemi, 130 refaktorizacemi a platným původním certifikátem. Referenční audity byly převzaty po ověření hashů, vstupů a nastavení.

Snímky dosažitelných pracovních polí ovlivňuje okamžik garbage collectoru. Porovnání auditu ukládá tyto tři hodnoty zvlášť. Změna nastala pouze v ověřovači po bězích, jeho původní verze i původní manifest zdrojů jsou uložené u výsledků.

Kontrola práce a paměti našla odstraněná opakovaná čtení jednoho prvku a jeho indexu při každém vhodném BTRANu. Na runtime je to 673 358 552 čtení, zachování obou zápisů a stejný počet eliminací v historii. Přibyly jen konstantní kontroly rozměrů a aliasů u vhodné pravé strany. Průchod používá stávající pole a historii přehrává jednou jako původní cesta. Prototyp byl ověřen ve Float64 na uvedené konfiguraci. Čtyři časování jediného velkého vstupu mají omezenou přesnost pro celkovou změnu v řádu jednotek procent.

Naměřené časy a nezměněné trajektorie z experimentu jsou uvedené v [protokolu experimentu](../../ft-btran-fused-capture/results/interpretation.md).
