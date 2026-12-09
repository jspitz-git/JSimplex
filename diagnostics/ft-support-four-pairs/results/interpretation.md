# Čtyři nové páry celého runtime.mps: původní a upravený řídký BTRAN

Osm nových řešení v samostatných procesech, pořadí R1–C1, C2–R2, R3–C3, C4–R4. Reference je původní řídký BTRAN, kandidát jeho již ověřená úprava správy podpory a indexu L; oba nad stejným posledním přímým FT. Historické časy ani nativní BTRAN bez adaptéru nejsou součástí tohoto srovnání. Produkční kód se neměnil, žádná integrace/commit/push.

| Pár | Pořadí | Reference (s) | Upravený (s) | Změna C/R | Úspora alokovaných bajtů |
|---:|:---:|---:|---:|---:|---:|
| 1 | R-C | 109.252385 | 102.949207 | -5.769% | 81,065,344 B |
| 2 | C-R | 103.369381 | 108.283155 | +4.754% | 81,075,760 B |
| 3 | R-C | 110.302877 | 102.797948 | -6.804% | 81,079,056 B |
| 4 | C-R | 108.129859 | 107.190783 | -0.868% | 80,999,696 B |

Průměr času R 107.763626 s, C 105.305273 s; poměr průměrů **-2.281%**. Průměr párových změn -2.172%, medián -3.319%, geometrický průměr -2.278%.

| Rameno | Minimum–maximum (s) | Výběrová směrodatná odchylka (s) | CV |
|:---|---:|---:|---:|
| Reference | 103.369381–110.302877 | 3.060921 | 2.840% |
| Kandidát | 102.797948–108.283155 | 2.843745 | 2.700% |

Páry s referencí první (1,3): průměr změn -6.287%; s kandidátem první (2,4): +1.943%. Obrácení vyvažuje prostý efekt pořadí, nevylučuje pomalejší ani nepravidelný drift systému.

Podmíněný 95% Studentův interval párového geometrického poměru je -10.261% až +6.415% (logaritmy poměrů, df=3). Předpokládá nezávislé přibližně normální párové logaritmy; čtyři páry tyto předpoklady ani nepřítomnost časového driftu nedokazují.

Interval zahrnuje nulu: tato série sama stabilní změnu času spolehlivě nerozlišuje od kolísání. Snížení alokovaných bajtů je samostatné zjištění, nikoli důkaz rychlosti.

| Běh | Celý solve (s) | GC (s) | Kompilace (ms) | Alokované GB | Počet alokací (mil.) | Peak RSS MiB |
|:---|---:|---:|---:|---:|---:|---:|
| R1 | 109.252385 | 4.057316 | 4.5062 | 16.043209944 | 207.540242 | 2785.36 |
| C1 | 102.949207 | 3.326696 | 4.1403 | 15.962144600 | 207.538690 | 2627.55 |
| C2 | 108.283155 | 3.715232 | 4.2815 | 15.962589448 | 207.538683 | 2564.96 |
| R2 | 103.369381 | 3.259892 | 3.8835 | 16.043665208 | 207.540243 | 2681.21 |
| R3 | 110.302877 | 3.608034 | 4.4051 | 16.043590632 | 207.540243 | 2560.48 |
| C3 | 102.797948 | 3.272621 | 3.1227 | 15.962511576 | 207.538686 | 2592.36 |
| C4 | 107.190783 | 3.607078 | 4.5254 | 15.962796456 | 207.538687 | 2551.62 |
| R4 | 108.129859 | 3.506541 | 4.4038 | 16.043796152 | 207.540908 | 2577.67 |

Kompilace a GC jsou uvnitř naměřených časů, nic se neodečítá ani neopakuje. Přesné bajty, počty, warmup i recompilation jsou v resources.csv. Peak RSS zahrnuje warmup, JIT, nativní heap a GC; není to retained memory adaptéru. Starší auditní maxima jedné vlastní kontextové paměti byla R 2 014 408 B / C 2 089 682 B (+75 274 B); jde o připnutou dřívější evidenci, nikoli nové měření retained memory. Nové plain běhy v čase neskenují paměť.

Všech osm řešení je OPTIMAL, original_primal_feasible=true a poslední skutečná původní certifikace=true s alespoň jedním úspěšným voláním. Každé má 29 944 iterací, 130 refaktorizací, factory_counts=[2,130,0], skutečný přímý FT/native a žádný backend/mode fallback. Finální bitový cíl, SHA celého primálu, status/message, iterace/refaktorizace, volby, input a factory/certifikace přesně souhlasí s příslušným úplným auditem.

Trajektorie obou beze změny převzatých prototypů byla úplně auditována dříve: hash zaznamenaných pivot/flip událostí, obou instrumentovaných reziduálních guardů a jejich počtů i stavů každých 80 iterací+end souhlasí. Každý z 29 912 skutečných jednotkových BTRAN byl nezávisle přepočten proti původnímu nativnímu tělu; update oracle a cílené Float32/64 testy jsou připnuté. Tato série nemění kernely, worker ani snapshot. Časované běhy zaznamenávají finální stav, nikoli všechny mezilehlé interní volby; jejich nové nezaznamenané mezistavy nelze vydávat za samostatně auditované.

Float64, dual/steepest_edge/direct FT/native240, legacy, presolve=true/scaling=auto, dodatečné řádkové/sloupcové volby a adaptivní řádkový adaptér vypnuté, relax_integrality=true, Inf/typemax(Int), jedno vlákno Julia/BLAS. Stejné kontroly, tolerance, přesnost a vstup. Čtení MPS, celé afiro a 100 iterací vstupu jako warmup jsou mimo čas; celé JS.solve včetně setupu, presolve, iterací, refaktorizací, recovery, postsolve a původní certifikace uvnitř. Včetně veškeré správy podpory, údržby indexu, fallbacků a WeakKeyDict; žádné odečítání prototypové režie.

Všech 164 suite zámků je děděno každým dítětem, osm procesů je sekvenčních a každý má jediný started marker/exit0; žádný retry. Plain má vypnuté Trace, pracovní čítače, oracly, stage clocks a paměťové snapshots; obě ramena mají stejnou malou factory/certificate kontrolu. Coarse Linux snímky před/po procesu zahrnují také warmup/JIT a nevysvětlují samy případné zatížení Windows.

Kontrola výpočetní a paměťové práce nenašla v této měřicí sérii novou zbytečnou práci ani změnu produkce: varianty jsou byteidentické, žádné nové vektorové skeny, solves, převody ani cache uvnitř iterací/refaktorizací/certifikace. Hashování a systémové snímky probíhají mimo čas. Měří se reálný součet celé práce obou již existujících variant; nelze přičítat procenta kernelu nebo méně bajtů přímo k rychlosti celého solveru.

Před spuštěním prošlo 17 Python testů acceptance/order/FD/no-retry a nezávislé review. Dřívější přerušený referenční audit kvůli chybě diagnostického pozorovatele je zachován v předchozí sérii; zde se neopakoval a nebyl vydáván za numerické selhání. Používá se původní dokončený připnutý audit. V nové sérii nebyl numerický solve zopakován.

Podrobnosti: summary.csv, resources.csv, summary-statistics.json, všechny raw TOML/process/started/comparison/system/log soubory, final-verification.json a artifact-seal.json. Čtyři páry a jeden model nestačí pro plošný integrační závěr.
