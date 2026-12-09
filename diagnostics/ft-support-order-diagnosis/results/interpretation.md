# Proč kolísají časy a co skutečně víme

Původní formulace „časy závisí na pořadí“ byla příliš silná. Čtyři páry ukázaly rozdíl mezi dvěma skupinami pořadí, nikoli kauzální důkaz vlivu samotné pozice v páru. První pozice byla pomalejší ve třech ze čtyř párů; tak malý vzorek nerozliší prostý efekt pořadí, časový drift a náhodu. Průměrná úspora původního R/C srovnání zůstává pozorovaných −2,28 %, nikoli prokázaný stabilní přínos.

Pro vyšetření proběhly čtyři NOVÉ celé solve **téže původní reference**, se stejným workerem, vstupem, snapshotem, volbami i warmupem. Nová telemetrie je vně procesu solveru; nenahrazuje ani nerozšiřuje původní čtyři výkonnostní páry. Všechny čtyři numerické výsledky přesně odpovídají původnímu dokončenému auditu, OPTIMAL, původní přípustnost a skutečná certifikace true, 29 944 iterací / 130 refaktorizací / factory [2,130,0], bez backend/mode fallbacku.

| Stejná reference | Celý solve s | GC s | Uživatelské cykly / ns běhu PMU | Cykly / instrukci | L1D refilly / 1000 instrukcí | Čekání ve frontě CPU s |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 103,142044 | 3,279886 | 4,407863 | 0,266370 | 6,558803 | 0,149679 |
| 2 | 100,905777 | 3,170252 | 4,435351 | 0,262122 | 6,242176 | 0,154110 |
| 3 | 101,725054 | 3,252038 | 4,412464 | 0,263091 | 6,858310 | 0,149623 |
| 4 | 101,684965 | 3,289905 | 4,408924 | 0,262848 | 6,494984 | 0,159108 |

Časy kolísají o 2,236 s (2,22 % mezi minimem a maximem), i když běží stále stejná varianta. Původní referenční rozpětí 6,933 s se v této nové monitorované sérii nereprodukovalo. Nové běhy proběhly přibližně o čtyři hodiny později; nemáme oprávnění vydávat současné podmínky za záznam podmínek původní série. Neporovnáváme nový průměr se starým jako speedup a nedopočítáváme „očištěné“ časy.

## Jiná zátěž počítače

Windows nejsou prázdné. Vedle vmmemWSL byly během solve aktivní ChatGPT, dllhost, dwm, svchost a další služby; konkrétní seznamy jsou v každém diagnostic-reference-N.analysis.json. ZAZNAMENANÉ ostatní procesy v omezeném top30 seznamu dohromady v průměru odpovídaly 34,2–44,7 % **jednoho** jádra (asi 1,9–2,5 % kapacity 18jádrového systému), zvlášť System přibližně 10,4–13,0 % jednoho jádra. Seznam dosáhl stropu30 v29/31,27/30,26/30 a28/30 vzorcích; nejde o úplný součet všech jiných procesů. Chybějící záznam není naměřená nula. Jmenované příspěvky jsou jen zaznamenaný příspěvek k celému vzorkovanému oknu. Není to důkaz, že je některý z těchto procesů příčinou starých výkyvů. Například čtvrtý běh měl největší tuto zaznamenanou ostatní zátěž, a přesto nebyl nejpomalejší.

Hlavní thread Julie podle schedstat běžel 99,829–99,843 % pozorovaného intervalu. Čekání ve frontě Linux scheduleru bylo jen 0,150–0,159 s na přibližně 101–103s solve, s rozdílem necelých 0,01 s. Cgroup nevykazuje throttling. **Vyčerpání CPU a čekání v linuxové frontě nevysvětlují nové sekundové rozdíly.** Windows/hypervisor může ovlivnit výkon hostitelského jádra i bez odpovídajícího Linux steal/wait signálu; tyto údaje proto nevylučují všechny formy hostitelského zásahu.

Samotný Windows WMI monitor měl měřitelnou práci: přibližně 13,7–15,7 % jednoho jádra (0,76–0,87 % celého 18jádrového systému), převážně WmiPrvSE; sběr trval asi 1,33–1,35 s a následovala 2s pauza. Jeho režii přiznáváme a neodečítáme. Nemáme současný kontrolní běh bez něj, takže nelze tvrdit, že měření nijak neovlivňuje. Linux sampler1Hz a případné čtení dílčí analýzy jsou rovněž vnější diagnostická práce. Žádný další LP benchmark současně neběžel; každá Julia zdědila všech 165 suite zámků.

## Takt a plánování jader

Efektivní uživatelské cykly za ns běhu čítače se lišily o **0,62 %**. Tento rozdíl je skutečně naměřený, ale nestačí sám na 2,22% rozpětí nových časů, natož na zpětné vysvětlení původních 6–7s výkyvů. Hodnota je odhad efektivního výkonu uživatelského kódu, přibližně 4,41–4,44 GHz; její jmenovatel zahrnuje i běh threadu v kernelu, zatímco čítač kernel/hypervisor nepočítá. Není to přesné okamžité měření hodin ani teploty.

Cena instrukce se současně měnila asi o **1,62 %**. Nejpomalejší nová reference má nižší efektivní cykly/ns a vyšší cykly/instrukci než nejrychlejší. To je pozorovatelný rozklad rychlosti vykonávání práce, nikoli přesný kauzální rozpočet ani dvě nezávislé příčiny. Čítače pokrývají hlavní thread, konzervativní interval uvnitř solve o 0,68–1,14 s kratší než celý solve a ne všechny pomocné GC thready. Detailní zprávy uvádějí přesné okno a počet instrukcí; rozdílné krajní úseky a instrukční mix omezují jemnou interpretaci CPI.

V 1Hz vzorcích se hlavní thread objevoval na 4–6 různých **virtuálních** CPU; sched výpis potvrdil v pozorovaných oknech4/3/6/4migrace. Pouhé přiřazení čísla vCPU k rychlé či pomalé třídě hostitele by bylo chybné. Windows samostatně ukazuje dvě třídy CPU setů: fyzické indexy0–5 mají EfficiencyClass0, 6–17 Class1. Microsoft uvádí, že vyšší třída znamená rychlejší, méně úsporné jádro. Qualcomm pro zjištěný X2E-88-100 uvádí 12 Prime a 6 Performance jader. Hyper-V plánuje virtuální procesory na logické procesory hostitele; jejich mapu zde nemáme. [Microsoft CPU sets](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-system_cpu_set_information), [Qualcomm specifikace](https://www.qualcomm.com/content/dam/qcomm-martech/dm-assets/documents/Snapdragon-X2-Elite-Product-Brief.pdf), [Microsoft Hyper-V scheduler](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/manage/manage-hyper-v-scheduler-types).

Nemáme časovou mapu vCPU→fyzické jádro. **Nepotvrdili jsme přesuny solveru mezi konkrétními fyzickými třídami, teplotní throttling ani změnu napájecího limitu.** Ve všech nových host vzorcích zůstalo AC=1, BatterySaver=0 a stejný aktivní základní power-scheme GUID 381b4222-f694-41f0-9685-ff5bb260df2e. Neměnili jsme režim napájení, prioritu ani solver affinity; teploty, ASUS fan/power profil a thread QoS zaznamenané nejsou.

Win32_Processor.CurrentClockSpeed vracel statických 4032 MHz a průměrný Windows ProcessorFrequency přes různě aktivní jádra přibližně 2573–2659 MHz. Ani jedno se nesmí zaměnit za takt jádra vykonávajícího Julii. Hardwarové čítače v guestu byly pro tento účel mnohem užitečnější; jejich základní instrukční význam ověřila známá tříinstrukční smyčka.

## Paměť a GC

Původní endpoint snímky měly stále přes 22 GiB available ve WSL a swap0. Nové časové řady měly nejméně 19,42 GiB available ve WSL a přes 11,3 GiB available na hostiteli Windows. Během sledovaných solve intervalů: **0 major page faults procesu Julie, 0 pswpin/pswpout, 0 použitého Linux swapu, 0 memory-full PSI stalls**. Drobná Windows hard-page-in aktivita se objevila (maximum121čtení/s v jednom vzorku první reference); procesní/guest data ji nepřiřazují poli solveru a nelze ji automaticky označit za swap Julie. Tlak na kapacitu RAM a diskové stránkování se jako hlavní příčina nového kolísání neprojevují.

Menších page faults procesu bylo asi151–175tisíc v pozorovaném okně; celkový system čas procesu činil přibližně0,34–0,42s. Pole stat pro /proc/PID jsou agregovaná přes proces (pozorované dva thready), zatímco schedstat a PMU zde patří hlavnímu threadu; tyto rozsahy nezaměňujeme. Celý alokační objem se mezi těmito identickými referencemi změnil jen o necelých0,003 % kolem16,044GB, počet přibližně207,54milionu je prakticky stejný. PeakRSS2,41–2,57GiB zahrnuje warmup/JIT/nativeheap a není retained memory adaptéru.

V nových bězích se vykázaný GC lišil pouze o0,120s. V původních osmi časovaných bězích vysvětloval rozdíl vykázaného GC například0,731s z6,303s v páru1 a0,335s z7,505s v páru3; průměrný GC rozdíl byl0,128s proti průměrnému rozdílu celého solve2,458s. Kompilace měla jen3–5ms. **Samotný vykázaný GC ani kompilace tedy hlavní časový rozdíl nevysvětlují.** To nevylučuje vliv rozložení objektů na cache/TLB a paměťovou latenci mimo GC.

L1D refilly na1000instrukcí kolísaly6,24–6,86 (9,87 % mezi krajními hodnotami) a poměr backend-stall cyklů přibližně27,95–28,76 %. Jsou to pozorované rozdíly v četnosti refill/backend událostí a v CPI; při omezeném časovém okně a měnícím se instrukčním mixu z nich neplyne konkrétní paměťová příčina ani chyba alokátoru. Počet L1 refillů nebyl monotónní podle celkového času — třetí běh měl více refillů než první, ale byl rychlejší. L1 refill není totéž co přístup do DRAM. Bez řízeného zásahu nelze tvrdit, že příčinou je právě ASLR, fragmentace, cache konflikty nebo migrace.

## Co z toho plyne

Prokázali jsme měnící se rychlost vykonávání téže numericky shodné varianty; v této nové čtveřici ji doprovází drobná změna efektivního taktu a větší změna cyklů na instrukci. Několikasekundové změny nelze vysvětlit čekáním ve frontě Linuxu, nedostatkem RAM, swapem či samotnou dobou GC. Windows přidávají reálnou další práci, ale její kauzální podíl na původních odchylkách **není doložen**. Přesnou příčinu původního zdánlivého efektu pořadí zpětně určit nelze, protože původní série nemá Windows/clock/physical-scheduling časovou řadu.

Další izolující krok, pokud bude potřeba odlišit tyto hypotézy, je řízené přiřazení fyzického hostitelského výkonového jádra s ověřením Windows/Hyper-V scheduling a teplot/power limitu, při stejném nezměněném solveru a vyváženém pořadí. Samotný taskset uvnitř WSL takovou fyzickou jistotu nedává. Neprovedli jsme tento zásah ani žádné globální „zrychlovací“ nastavení. Pro malé deklarované přínosy je nutné dál zaznamenávat prostředí, předem stanovit pořadí a podmínky přijetí; nevyhazovat zpětně pomalé vzorky, neodečítat monitor ani nepřepočítávat wall čas jednoduše podle GHz, když se mění i CPI.

## Ověření a artefakty

Čtyři nové solve exit0,112exactfinal checks proti správnému původnímu auditu, kontrola host pokrytí u každého běhu, všechny165zámky po konci volné; Windows monitor se ukončil exit0 sám podle vlastního stop markeru. Původních216sealed artefaktů a615produkčních source/test hashů je beze změny. Nové timed mezistavy nejsou samostatně auditované; používáme nezměněné prototypy s připnutou předchozí trajektorií a nové exactfinal výsledky. Žádný numerický solve se neopakoval.

Před spuštěním prošlo16harness testů a6kalibrací obou raw PMU domén. Generický PMU první doménu nepokrýval; tento chybný diagnostický předpoklad byl odhalen před solve a evidence ponechána. Příprava dále odhalila nedostupný C compiler a omezení Windows script-file/power WMI provideru; stávající as/ld a čtecí API byly použity bez instalace a změny politik. Poslední checker původně zahrnul pozdější host vzorky, které při prvním ověření po jednotlivém child ještě neexistovaly; původní checker je archivován, opraven jen tento postprocessing na přesně uložený časový úsek. Nezávislá finální kontrola dále odhalila neodstraněné mezery před dvojtečkou v klíči se.nr_migrations a procesní rozsah některých stat polí; parser a popisky byly opraveny a výsledky z raw znovu spočteny. Opraven i popis zkráceného top30 seznamu. Původní postprocessing/výstupy jsou zachovány s SHAmanifestem. Runner, piny, solver ani numerické výsledky se kvůli tomu neměnily a žádný solve se neopakoval.

Výpočetní/paměťové review nenašlo nové numerické skeny, solves, kopie, konverze či retained cache v solveru; ten je byteidentický. Externí monitor má přiznanou CPU/I/O režii a uchovává pouze skalární průběhy, nikoli solver workspace. Linux1Hz a Windows přibližně3,3s vzorky mají omezené časové rozlišení. Výsledky/CSV/rawJSONL/comparison/phase/process/source-piny a final-verification.json jsou v tomto adresáři; staré čtyři výkonnostní páry zůstávají v původní sérii.
