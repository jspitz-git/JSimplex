# Cache validace L po GC: celé runtime.mps

Opakované validace nezměněné L po GC byly odstraněny. **Zrychlení celého solve se nepotvrdilo:** první pár vyšel pomaleji, druhý rychleji. Dva páry nepodporují závěr o trvalém zrychlení ani regresi.

Referencí je dosavadní adaptivní FTRAN z předchozí série. Obě ramena používají stejný přímý FT a adaptivní FTRAN; kandidát mění pouze metadata cache validace L. Historické časy nejsou součástí výkonového srovnání.

| Pár | Pořadí | Reference s | Kandidát s | Změna kandidáta |
|---:|:---:|---:|---:|---:|
| 1 | R-C | 97.541186 | 99.522190 | +2.031 % |
| 2 | C-R | 98.186708 | 97.619221 | -0.578 % |

Průměry **97.863947 → 98.570705 s**; poměr průměrů **+0.722 %**. Aritmetický průměr párových změn +0.726 %.

Rozsah časů reference: 97.541186–98.186708 s; kandidát: 97.619221–99.522190 s. Měření pokrývá jedinou úlohu a počítač. Afinita nezaručuje pevný takt ani výhradní rezervaci jádra.

## Oprava a počet validací

Slabý odkaz na neměnný obal SparseMatrixCSC může po GC zaniknout, přestože faktor i podkladová pole zůstávají živé. Kandidát proto používá slabé odkazy na tři měnitelná pole colptr, rowval a nzval. Zásah cache vyžaduje jejich shodné identity a šest celočíselných údajů: rozměr pracovního vektoru, rozměry matice a délky polí. Token se porovnává; nepočítá se hash.

Původní validační smyčka L i veškerá numerická aritmetika, kontroly, tolerance a rozhodovací prahy jsou byteově shodné. Nová pole, rozměry, délky, jiný faktor nebo explicitní invalidace vyvolají původní validaci. Úmyslná změna obsahu read-only L nadále vyžaduje explicitní invalidaci. Cache uchovává i záporný výsledek. Slabé odkazy nepřidržují staré faktory ani jejich pole.

Původní varianta nejprve reprodukovala závadu: očekávaný RED, 6 úspěšných a 1 neúspěšný assertion, pět validací místo jedné přes čtyři plná GC. Opravená varianta prošla 7/7 a provedla jedinou validaci. Dále prošlo 32 assertions vlastnictví/invalidace a 189 integračních assertions původních numerických ochran.

| Přehrání 14 uložených stavů | Faktorů | Ověřených bloků | Validací L | Účtovaných položek L |
|---|---:|---:|---:|---:|
| wrapper | 28 | 168 | 112 | 4383352 |
| arrays | 28 | 168 | 28 | 1095838 |

Přehrání používá původní aritmetiku jako nezávislý oracle a vkládá GC mezi použití faktorů. Úspora 112 → 28 validací dokládá odstranění opakovaných scanů. Nejde o výkonové měření celého solveru; uložené stavy nemají váhy podle četnosti v celém solve.

| Nový runtime audit | Validací L | Účtovaných položek L | Přepočtených L RHS | Přepočtených U RHS |
|---|---:|---:|---:|---:|
| reference | 193 | 12867292 | 60070 | 78587 |
| candidate | 132 | 8780682 | 60070 | 78587 |

Runtime audit tedy potřeboval o 61 validací méně. Počty U zahrnují také dřívější oracle volání DSE. Auditní četnosti nejsou četnostmi časovaného solve. V časovaných procesech jsou pracovní čítače vypnuté; prázdný slovník neznamená nula skutečných validací.

## Práce a vlastnictví paměti

Nezávislá kontrola nenašla nový zbytečný scan, basis solve, numerickou kopii, konverzi ani numerický scratch. Zásah cache přidává dvě identity a pět skalárních porovnání oproti původnímu zásahu, vše O(1). Skutečný miss vytvoří dvě WeakRef navíc a větší konstantní záznam. Původní validace O(n + nnz L) zůstává při změně L nebo invalidaci; odpadá pouze nadbytečné opakování po GC. Překryv strukturální validace s BTRAN není předmětem této změny.

Metadata jsou konstantní na živý cachovaný faktor a nerostou s rozměrem, počtem nenulových prvků ani délkou řetězce aktualizací. Testy ověřují jednotlivé výměny polí, rozměry/délky, zápornou cache, explicitní invalidaci, oddělené kopie, refaktorizaci a uvolnění starých polí. WeakKeyDict může uchovat kapacitu svých bucketů; některé globální kapacity mohou zůstat zahřáté z warmupu.

## Numerická shoda

Všech šest nových úplných auditů afiro/sc50a/runtime skončilo OPTIMAL, s true original_primal_feasible a úspěšnou skutečnou původní certifikací. Nová runtime reference přesně souhlasí s připnutým auditem dosavadního adaptivního FTRAN. Kandidáti přesně souhlasí s novými referencemi v hashi/počtech pivotů, flips a guard výsledků, ve vzorcích stavu každých 80 iterací + konec a v konečných údajích. Každý adaptivní L/U blok byl v auditu nezávisle přepočten původní aritmetikou.

Všechna čtyři nová časovaná řešení skončila OPTIMAL a přesně souhlasí s auditem stejného ramene v konečných polích, včetně bitového cíle, primal SHA, statusu, iterací/refaktorizací, options, vstupu a factory údajů. Celkem bylo ověřeno 240 porovnání polí. Runtime: 29 944 iterací, 130 refaktorizací, factory [2, 130, 0], skutečný direct/native bez fallbacku, true původní primal feasibility i certifikace. Mezistavy časovaných procesů nejsou zaznamenané; jejich úplný trace se netvrdí.

Optimalizovaný rozsah je Float64/TrialLowerBackend. Float32 testuje nezměněnou běžnou větev správce, nikoli optimalizovaný Float32 backend. BigFloat optimalizace ani celá produkční sada nejsou tímto experimentem pokryté. Změna nezasahuje alias/rounding/FTZ/failed-update ochrany; ne všechny tyto situace byly nově empiricky vyvolány.

## Podmínky měření a skutečné jádro

Float64, dual/steepest_edge, přímý FT/native240, legacy, presolve, scaling=auto, relax_integrality=true, Inf/typemax(Int), jedno Julia a BLAS vlákno. Tři doplňkové presolve volby a row adapter jsou vypnuté. Obě ramena mají stejný poslední BTRAN a adaptivní FTRAN.

Pořadí čtyř samostatných procesů je R1, C1, C2, R2. Načtení MPS a warmup (celé afiro + 100 iterací vstupu) jsou mimo čas. Měří se celé JS.solve včetně setupu, presolve, iterací, správy cache, refaktorizací, recovery, postsolve a původní certifikace. GC i kompilace jsou započtené bez odečtu a opakování. Plain běhy nemají Trace, pracovní čítače, oracle ani snapshoty; původní pozorování factory/režimu/certifikace je symetrické.

Tři 12s ne-LP pulzy se stejnými prahy 0,65/0,2 mapují guest CPU 2 na skutečné Windows Group 0 CPU 12, které patří do nejvyšší výkonnostní třídy a nemá SMT sourozence. Native marker a ETW potvrzují 236,558 dispatchů měřeného vlákna během časovaných intervalů a 790,003 příchodů/odchodů v celých obálkách child procesů, všechny na CPU 12. Všechna guest child vlákna zůstala na CPU 2. Trace se beze ztrát a chyb dekódování zastavil a vyprázdnil; původní afinita byla přesně obnovena. Vnější monitoring je započtený a jeho režie nebyla izolována.

## GC, kompilace, alokace a RSS

| Rameno/opakování | GC s | Kompilace ms | Alokace | Bytes | PeakRSS MiB |
|---|---:|---:|---:|---:|---:|
| reference/1 | 3.304883 | 4.2631 | 207,539,413 | 15,962,631,416 | 2664.379 |
| candidate/1 | 3.168705 | 4.6004 | 207,539,479 | 15,961,997,000 | 2687.223 |
| candidate/2 | 3.361680 | 4.6698 | 207,539,477 | 15,962,866,072 | 2592.137 |
| reference/2 | 3.300833 | 3.9430 | 207,539,399 | 15,962,214,120 | 2588.887 |

Průměr reference: GC 3.302858 s; kompilace 4.1031 ms; bytes 15,962,422,768; alokace 207,539,406; peakRSS 2626.633 MiB.

Průměr candidate: GC 3.265193 s; kompilace 4.6351 ms; bytes 15,962,431,536; alokace 207,539,478; peakRSS 2639.680 MiB.

Rozdíl průměrů kandidát−reference: +72 alokací a +8,768 B při přibližně 15,962 GB alokovaných na solve; peakRSS +13.047 MiB. Kompilace byla nenulová ve všech čtyřech bězích. PeakRSS obsahuje warmup/JIT/GC a native heap, není retained paměť samotné cache. Rozdíly procesních maxim nelze připsat pouze změně Proof.

PMU údaje v resources.csv pocházejí z vnitřních vzorků hlavního vlákna v user módu; nejsou přesným součtem všech instrukcí/vláken celého solve. Windows Performance je samostatný hlášený údaj. Časy se těmito údaji nenormalizují.

## Provenience a omezení

Ověřeno 168 source pinů, 1 958 hlavních reference pinů a tři doplňkové reference piny historického auditu/sealu/final verification. Historický audit souhlasí s dříve dodaným sealem. Beze změny zůstalo 615 produkčních source/test souborů, HEAD a uživatelský diff .vscode/settings.json. Kernel/snapshot/vstupy jsou vlastněné byteově shodné kopie. Všech 168 suite locks bylo po dokončení volných; numerické child procesy je dědily.

Původní experiment i jeho hotové výsledky jsou zachované. Žádný numerický retry, produkční integrace, commit ani push. Očekávaný RED je archivován. Původní auditní trace vydává známý soft-scope warning ex; jeho soubor je byteově shodný, audity prošly a plain jej nenačítá. Windows helper používá dočasný nativní EncodedCommand/UAC bez globální změny policy, priority nebo afinity celého VM procesu.

Surová data: TOML/comparison/log/process/started, Linux vzorky, Windows CSV a binding/restoration údaje. Souhrny: summary.json/csv, resources.csv, proof-replay-summary.csv; nezávislá kontrola final-review.md/json, final-verification.json a artifact-seal.json. Dva páry na jediném modelu neprokazují obecný přínos.
