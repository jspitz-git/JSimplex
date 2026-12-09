# Celý runtime.mps: řídké jednotkové BTRAN přímého FT

Celý solve neprokázal přesvědčivé zrychlení: první pár +0.620 %, druhý -2.508 %, poměr průměrů -0.951 %. Smíšené dva páry a malý průměrný rozdíl zatím neodůvodňují integraci této varianty.

Časy jsou z nových úplných řešení obou ramen na stejné historické revizi posledního přímého FT kandidáta. Nejde o současný produkční FT ani HH. Změnou je výhradně zapnutí SparseRoute; BTRAN reuse, jeho přesné kontroly, cache U, společné FTRAN, spike a fused construction jsou v obou ramenech shodné. Produkční zdroje ani jiné rozpracované změny se neměnily.

## Celý solve

Float64, dual/steepest_edge/directFT/native240/legacy, presolve a scaling auto, extra row sparsification/column merging/dominance a row adapter vypnuté, relax_integrality=true, Inf/typemax, 1 Julia/BLAS thread. Stejný vlastněný runtime.mps/snapshot/kernel. Načtení MPS, celé afiro a100iterací vstupu mimo čas; setup/presolve/iterace/refaktorizace/obnova/postsolve/původní certifikace uvnitř. V čase jsou veškeré WeakKeyDict lookupy, příprava/fronty/masky/reverzní index L, invalidace a fallback. Nic se neodečítá. Každý běh samostatný proces, pořadí R1 C1 C2 R2. Reference je SparseRoute vypnutý ve stejném wrapperu: přepínač a finally lookup jsou společné a započtené v obou ramenech. Srovnání je zapnuto/vypnuto v tomto harnessu, nikoli přesný rozdíl vůči starému kernelu bez wrapperu.

| Pár | Reference (s) | Kandidát (s) | Změna |
|---|---:|---:|---:|
| 1 | 96.885950 | 97.486974 | +0.620 % |
| 2 | 97.808262 | 95.354810 | -2.508 % |
| Průměr | 97.347106 | 96.420892 | -0.951 % |

Záporná změna znamená kratší řešení. Dvě opakování na jednom modelu a počítači mají omezenou průkaznost, zvlášť pro malé rozdíly. Dřívější procenta ze14stejně vážených uložených stavů nebyla váhami celého solveru a nebyla použita jako reference rychlosti.

Rozpětí dvou referenčních časů je 0.922312 s, kandidátních 2.132163 s. Jde jen o rozpětí dvou vzorků, nikoli odhad intervalu spolehlivosti.

## Zdroje

| Běh | GC (s) | Compile/recompile (s) | Alokace | Bytes | Peak RSS (B) |
|---|---:|---:|---:|---:|---:|
| reference 1 | 2.520636 | 0.003184/0.000000 | 207538439 | 15954957320 | 2937171968 |
| candidate 1 | 2.734819 | 0.003852/0.000000 | 207540242 | 16043522744 | 2457284608 |
| candidate 2 | 2.692285 | 0.003038/0.000000 | 207540244 | 16043567368 | 2579312640 |
| reference 2 | 2.741228 | 0.003155/0.000000 | 207538440 | 15954637784 | 2929115136 |

Kandidát přidal vůči referenci v párech 88565424 / 88929584 alokovaných B a 1803 / 1804 alokací. Je to kumulativní práce alokátoru, nikoli trvale držená paměť.

Veškerá případná kompilace a GC jsou v uvedeném čase zahrnuty bez odečtu nebo opakování. Peak RSS zahrnuje warmup, JIT, native heap a GC; není to retained memory samotného solve ani nového indexu. Audity mají navíc replay oracly a numerické buffery, jejich časy/RSS nejsou rychlostním benchmarkem. Původní soft-scope warning v nezměněném trace.jl zůstal v auditních lozích, není numerickým selháním.

## Numerická shoda

Všech10procesů skončilo úspěšně. Oba runtime audity i4plain řešení jsou OPTIMAL s 29944 iteracemi/130 refaktorizacemi, original_primal_feasible=true a skutečným posledním původním optimality certificate=true (truecalls>0). Cíl bitově a SHA celého primal shodné. Input/options/threading/skutečný direct nativní backend/factory counts/no fallback ověřeny. Žádné změny tolerancí/policy/precision.

Nové úplné afiro/sc50a/runtime audity v obou ramenech mají stejný zaznamenaný proud všech dokončených pivot/flip událostí, původní dva residual guard hashe/počty a vzorky stavu80+end proti předchozímu optimalizovanému FT i mezi sebou. Rovněž stejné BTRAN reuse/joint work/FTRAN-pair/spike/fused-build counts. Každé ze 29912 jednotkových BTRAN v kandidátním runtime auditu bylo celé nezávisle přepočteno uloženým původním nativním tělem: přesný výstup, factor.work, spike, lower.work a zachycený U řádek/header. Referenční audit má 29912 takových přepočtů. Původní nezávislý update oracle zůstal aktivní. Tyto diagnostické přepočty nepřidávají nové akceptační tolerance a jejich práce je oddělena od skutečných route counts.

Plain neobsahuje Trace, work počítadla, FullOracle, kopie jeho vektorů ani memory sampling. Každý plain finální výsledek je přesně porovnán s auditem stejného ramene. Nezaznamenané mezistavy či všechna interní rozhodnutí plain běhů netvrdíme jako zaznamenaná; samostatné audity prokazují trajektorii při instrumentaci.

## Skutečné použití a práce

Celkem jednotkových BTRAN v auditu: 29912. Řídké U dokončeno 27518 (91.997 %); řídké Lᵀ dokončeno 16427 (54.918 %). Krátký suffix použil původní cestu 2394krát, husté U 0krát, nepodporované prostředí 0krát; husté L fallback 10853krát. Neﬁnite replay U/history/L: 0/0/0. Původní dolní cesta při identity/unsupported L: 238.

Každé volání přidává discovery a maskové testy při plných průchodech sloupci/permutacemi; původní FT historie se nadále skutečně celá provádí. U incidence se pouze čte, nepřidává se nová trvalá U reprezentace. L-index vzniká jednou pro neměnnou L, je zneplatněn po skutečné úspěšné refaktorizaci. Jeho příprava zahrnuje validaci L/scalingu, dvě offdiag průchody, prefixový průchod a dočasný kurzor; všechny tyto operace jsou v plain čase. Fronty/masky jsou omezené rozměrem, nevytvářejí se pro levný early fallback. Žádný nový basis solve ani nový numerický Float64 vektor není potřeba v plain prototypu.

Skutečné stavby reverzního L-indexu: 126, invalidace kontextu 125, vytvoření kontextu 2. Maximální vlastněná kapacita jednoho kontextu v auditu: 2014408 B. Paměťové vzorky pre/post každé refaktorizace a na konci jsou v memory.csv. Kontrola holds_current_lower=true všude a post_refactor nemá starou L/index. Context reachable bytes zahrnují sdílenou již existující L; nejde o přírůstek retained memory celého solveru. Šest auditních numerických bufferů pro původní přepočet je vykázáno samostatně a v plain neexistuje.

Čítače v work-summary.csv/json obsahují i neúspěšné hledání/částečnou práci a následující původní fallback. U čítače jsou pro jednotkovou cestu a již respektují původní prefixovou optimalizaci; původní finish/lower/history čítače zahrnují i obecné BTRAN téhož faktoru. Počty vynechaných koeficientů se nesmějí vydávat za procenta zrychlení celého řešení. Audity obsahují i jednotlivé kontroly původního native update/certification/recovery, plain je nezlevňuje.

## Ověření a omezení

Vlastní kernel/snapshot/prototyp a vstupy jsou byteidentické s původem; root src/test a uživatelský tracked diff beze změny. Všechny číselné reporty se ukládají před akceptací/metadaty; exception a partial salvage nezávisle. Žádné automatické opakování jobu ani změna živých pinů. Prelaunch metadata acceptance testy RED4opomenuté validace→GREEN12testů; původní cílené735+294+133assertions jsou připnuté. Nový algoritmus se nepřidával.

Toto je izolované měření posledního přímého FT kandidáta na runtime.mps. Neprokazuje plošný přínos na jiných úlohách/preciznostech/architekturách a nepředstavuje integraci ani commit/push. Rozhodnutí o dalším vývoji má vycházet z nových celkových časů a režie, nikoli ze samotných řídkých mikrobloků.
