# Řídké BTRAN: režie podpory a recyklace indexu L

Nové celé solve proti předchozímu řídkému prototypu: změny +1.135 % / -6.940 %, poměr průměrů -3.069 %. Záporné číslo znamená kratší čas. Jsou to dvě opakování na jednom modelu/počítači; malé změny mají slabou průkaznost.

## Proč mikroblok nepřinesl odpovídající celý solve

Nové diagnostické profily používají skutečnou celou runtime trajektorii, stejné vstupy/konfiguraci a původní nativní aritmetiku. Oba OPTIMAL29944/130, všechna zaznamenaná pivot/flip/2residualguard/state80+end/final data přesně odpovídají dodanému auditu. Původní nativní cesta a předchozí SparseRoute mají stejné fáze a počty volání; profil přidává stage clocky s přesnou inverzí všech17anotací, a proto jeho časy nejsou rychlostní benchmark. Žádné work/oracle čítače v profilovaných kernellech. Kompilace profilů je v raw TOML, nic se neodečítá.

| Skutečný jednotkový BTRAN | Native | Předchozí SparseRoute |
|---|---:|---:|
| Celkem | 13.434836 s | 12.796655 s |
| Horní část včetně discovery/gate/fallback | 6.875037 s | 4.728408 s |
| Finish: permutace/historie/L včetně správy | 4.187420 s | 5.663155 s |

Na skutečné posloupnosti jednotkové BTRAN zkrátilo čas jen o 4.75 %, nikoli o15% ze14stejně vážených uložených stavů. Úsporu horní části 2.147 s z velké části spotřeboval dražší finish (+1.476 s). Jednotkové BTRAN tvoří přibližně13% tohoto instrumentovaného celého solve, takže čistá úspora0,638s odpovídá jen asi0,6% celého profilu. To vysvětluje malé a smíšené celkové výsledky; nejde o důkaz přesné rychlosti z jednoho profilu.

Předchozí řídká cesta: Udiscovery 0.870 s, Ldiscovery 0.837 s, permutace+podpora 1.272 s, historie+podpora 0.797 s. Účet lower.index (včetně všech27518cached lookupů a126sestavení) je jen 0.048 s. Přestavby tedy vysvětlují alokace, ale nejsou hlavním časovým problémem. Stagečásti jsou disjunktní; unit.total zahrnuje také původní inicializaci/capture/wrapper a režii samotných clocků. Generic BTRAN mimo jednotkové volání zde není zaměňován za jednotkové.

Původní workcounts ukázaly659milionů graphvisits,620milionů mapování podpory a přenos podpory při475milionech operací historie. Výpočet samotných prvků ptr+cursor+cols za126indexů dává87,562,184B (125reduced Lrozměr22351,1original L43021,5271229offdiag položek celkem), proti průměrným88,747,504B dodatečných alokací v předchozí sérii. Zbytek tvoří kontexty a hlavičky/alokační zaokrouhlení; toto je účet prvků, nikoli měření allocatoru po funkcích.

## Izolovaná změna

- Historie a numerická permutace se počítají původním pořadím bez nesení support metadat. Pro L se přesné nenulové vstupy najdou při jeho již nutné kopii do existujícího b.work; žádný další full-vector scan ani Float64 buffer. iszero je přesný test nuly, zahrnuje subnormály; nepoužívá toleranci a nic malého neodstraňuje. Konzervativní L graf dále zahrnuje i uložené nulové koeficienty. Původní sign-zero oprava a nefinite replay z nezměněného zdroje zůstávají.
- Dense fallback používá přesnou kopii původního backend těla, z níž je odstraněna pouze již dokončená kopie vstupu. Inverzní AST kontrola tuto jednu změnu prokazuje; ostatní numerické výrazy/pořadí/škálování/fallback beze změny. Alias source===b.work či rozměrová odchylka jde přímo původní cestou; nefinite po částečné aritmetice vždy znovu kopíruje původní zdroj.
- Byte Bool značky nahrazují BitVector kvůli četným hot lookupům. Stojí navíc přibližně1,75n bajtů na kontext oproti dvěma bitovým maskám. Přínos posuzujeme celým měřením, ne nižším počtem instrukcí samotným.
- ptr a cols se recyklují. Samostatný cursor se nealokuje: během sestavení slouží jako kurzory ptr a následným zpětným posunem se přesně obnoví začátky řádků. Pořadí hran se nemění. Kapacita roste řízeně o25% a je omezená2max(n,currentoffdiag). Nadbytečná kapacita se uvolní již při invalidaci proti NOVÉ L, i kdyby všechny další jednotkové cesty zůstaly v early fallbacku. Stará L se ihned odváže; při změně rozměru se kontext zahodí. Žádný nový basis solve.

## Celé solve: starý řídký → upravený řídký

Obě ramena mají SparseRoute zapnutý a stejný poslední přímý FT základ v owned historical snapshot, včetně BTRAN reuse, cacheU, pair FTRAN, prepared spike a fused build. Nejde o současný produkční FT/HH ani porovnání čísel z různých sérií. Float64 dual/steepest_edge/directFT/native240/legacy,presolve/scalingauto,extra3presolve přepínače a rowadapter false,Inf/typemax,relaxtrue,1Julia/BLAS. MPSread a warmup afirofull+input100 mimo čas, celýJS.solve(setup/presolve/iterace/refaktory/recovery/postsolve/certifikace) uvnitř. Veškerá správa/WeakKeyDict/buffery/fallback/GCcompile započteny. Čtyři oddělené procesy R1C1C2R2. Plain nemá stage clocks/Trace/work/oracles/memory sampling.

| Pár | Původní SparseRoute(s) | Upravený(s) | Změna |
|---|---:|---:|---:|
| 1 | 102.297337 | 103.458131 | +1.135 % |
| 2 | 111.087156 | 103.378049 | -6.940 % |
| Průměr | 106.692247 | 103.418090 | -3.069 % |

Rozpětí referencí je 8.789819s, kandidátů 0.080081s. Referenční rozpětí je větší než rozdíl průměrů 3.274157s. Pozorovaný průměr−3,07% tedy není prokázaný speedup. Kompilace zůstala3,5–6,1ms; GC referencevzrostl3,288→4,198s a sám nevysvětluje celé rozdíly časů. Příčina zbývajícího kolísání nebyla diagnostikována.

## Zdroje a paměť

| Běh | GC(s) | Compile/recompile(s) | Alokace | Bytes | PeakRSS(B) |
|---|---:|---:|---:|---:|---:|
| reference 1 | 3.288129 | 0.003544/0.000000 | 207540247 | 16043897048 | 2666315776 |
| candidate 1 | 3.353911 | 0.003953/0.000000 | 207538687 | 15962556584 | 2800820224 |
| candidate 2 | 3.241413 | 0.006127/0.000000 | 207538684 | 15962443720 | 2777559040 |
| reference 2 | 4.198056 | 0.004286/0.000000 | 207540246 | 16043415128 | 2691399680 |

Rozdíl alokovaných bytes v párech: -81340464 / -80971408 B; počty alokací -1560 / -1562. Původní zahřátá malá přestavba3392B vs nová instrumentovaná48B. Celkové bytes jsou kumulativní alokace, nikoli retained memory.

Maximum vlastněné kapacity jednoho kontextu: původní2014408B, nový2089682B. Vyšší možná rezervovaná kapacita je omezený kompromis recyklace a byte značek. Všechny nové kandidátní pre/post refactor a end vzorky potvrzují holds_current_lower i capacity bound. Context reachable zahrnuje již existující readonly L; nejde o čistý přírůstek retained memory úlohy. Peak RSS obsahuje warmup/JIT/GC/nativeheap a může kolísat bez vazby na2MBmetadata. Auditní numerické replay buffery a jejich čas/RSS nejsou plain režie.

## Numerická a harness validace

Čtyři nové malé full audity, nový kandidátní runtime audit a4nová plain řešení OPTIMAL, runtime29944iter/130refaktor, original_primal_feasible=true a původní skutečný optimality certificate last=true/truecalls>0. Bitový cíl/primalSHA/options/input/factory/no fallback shodné. Každé z29912unitBTRAN v kandidátním runtime auditu a v připnutém předchozím úplném referenčním auditu přesně přepočteno původní nativní cestou včetněwork/spike/lowerwork/captured Urow/header; původní update oracle zachován. Zaznamenané pivot/flip události, dva residual guard streamy/počty, state80+end a funkční pair/spike/fused/jointcounts exact proti dodanému auditu i přes obě ramena. Nezaznamenané plain mezistavy netvrdíme jako zaznamenané; každý plain endpoint exact proti odpovídajícímu auditu (kandidát proti novému, reference proti připnutému úplnému).

Prošlo1211cílených assertions a následná1observerregrese:735numerické/Float32fallback/alias/rounding/FTZ/nonfinite a kopie,294na14storedstates,133souvislé výměny/refaktory,12CSRreuse/cap,31exact-source/underflow/zeros a6idlecapacity. Skutečné RED→GREEN kroky: cache reuse10pass2fail→12pass; seed25pass6fail→31pass; reviewidlecap4pass2fail→6pass. Jeden cache-green pokus skončil parser chybou2e+n před testem/solve; správně2*e+n, archivován a opraven, není behaviorální RED ani numerické selhání. Všechna původní data a chyby zůstaly zachované, před opravami konec+volné163locks ověřeny. Žádná neoptimální LP se neopakovala.

Nový referenční runtime audit byl přerušen při iter240 chybou auditního memory observeru: chyběl import SparseArrays/nnz. Oba procesy skončily a163zámků bylo volných, původní zdroje/piny/vstupy/logy/partial reporty archivovány s279SHA. Nebyl vrácen NUMERICAL_ERROR; nebyl to dokončený solve a tento pokus jsme neopakovali. Referenční numerická evidence je explicitně připnutý dřívější úplný runtime-candidate-audit z ft-support-full-solve: reference-route je s jeho kernelbyteexact a nový oldSparse profile má přesnou trajektorii. Všechny4časované běhy jsou nové, referenční časy se nepřebírají z historie. Import opraven jen v auditním modulu; nový observerRED zachytil chybu a GREEN prošel. CSVmemory pole capbound pro připnutou starou referenci chybí, není dodatečně vymyšleno.

Work-summary obsahuje skutečné seed/graph/scan/copy/reuse počty včetně neúspěšné přípravy a fallbacku, oddělené od native audit replay. Lower/history native finish počty zahrnují i generic BTRAN, Upper je jednotkové. Méně koeficientů/operací není automaticky celé-solverspeedup. Nové sdílení nepřidává Float64 vektor, nezměnilo toleranci/precision/policy a nezrušilo žádný numerický safeguard. Root zdroje a ostatní tracked diff beze změny, produkční integrace/commit/push nebyly provedeny.

Dvě opakování a jediný model/architektura nedávají obecnou garanci. Změny z profilování jsou diagnostické časové indikace, rozdíl nových plain celých řešení je relevantní měření přínosu.
