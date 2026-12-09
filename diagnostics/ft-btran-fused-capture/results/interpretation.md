# Společný průchod pro zachycení řádku FT a permutaci BTRANu

| Rozsah | Pár 1 R → C (s) | Změna | Pár 2 R → C (s) | Změna |
|---|---:|---:|---:|---:|
| Zachycení a permutace | 1.4287 → 0.8267 | -42.13 % | 1.4768 → 0.8326 | -43.62 % |
| Celý BTRAN | 13.6128 → 12.8691 | -5.46 % | 13.4872 → 12.8247 | -4.91 % |
| Celé řešení | 99.7650 → 98.8029 | -0.96 % | 98.7207 → 98.6634 | -0.06 % |

Čtyři čerstvé úplné běhy v pořadí R1 C1 C2 R2. Časy dílčího průchodu jsou součtem výlučných stopek zachycení a permutace včetně společné větve. Zápis údajů o zachyceném řádku měří původní stopka zachycení. U společné větve je tento zápis až za její dílčí stopkou a patří stále do času BTRANu. Dílčí čas je uvnitř BTRANu a BTRAN je uvnitř času řešení. Stopky i GC jsou uvnitř měření. Načtení MPS a warmup jsou mimo. ARM64 WSL, jedno virtuální CPU a jedno vlákno Julie i BLAS.

Sloučení se aktivovalo při 29,912 z 31,319 BTRANů. Odstranilo 673,358,552 opakovaných čtení prvku z pracovního vektoru a jeho fyzického indexu. Oba původní zápisy zůstaly. Jednotlivé přístupy vyjadřují práci ve zdrojovém kódu. Skutečný provoz paměti se neměřil. Na jedno BTRAN přibyla konstantní kontrola rozměrů, aliasů a použitelnosti větve. Velikost stávajících pracovních polí a počet numerických průchodů historií se nezměnily.

Synchronizace historie v párech R → C (s) 0.2087 → 0.2877 a 0.2520 → 0.2020. Kandidát kolem synchronizace zachovává původní zachycení i při výjimce.

| Běh | Warmup (s) | GC (s) | JIT (ms) | Alokace | Alokované bajty | Max. RSS MiB |
|---|---:|---:|---:|---:|---:|---:|
| reference-1 | 29.892 | 3.162 | 3.649 | 207,539,486 | 15,963,563,080 | 2550.6 |
| candidate-1 | 29.633 | 3.157 | 4.401 | 207,539,486 | 15,963,587,224 | 2491.5 |
| candidate-2 | 30.551 | 3.422 | 4.124 | 207,539,481 | 15,963,737,704 | 2500.5 |
| reference-2 | 29.208 | 3.152 | 3.567 | 207,539,488 | 15,963,194,344 | 2469.1 |

Každý měřený běh runtime skončil OPTIMAL s 29 944 iteracemi a 130 refaktorizacemi a prošel původní přípustností a certifikátem. U úplných auditů kandidáta na afiro, sc50a a runtime souhlasí pivoty, výsledky reziduálních kontrol, vzorkované stavy i konečné řešení s již uloženými audity. Původní výpočet v kontrolním orákulu porovnal každý jednotkový BTRAN včetně obou pracovních vektorů a platnosti zachyceného řádku. Reference byla auditovaná dříve a její zdroje, vstupy a nastavení mají ověřené shodné hashe. Tolerance a aritmetika substitucí, replay historie a certifikační kontroly se neměnily.

## Přehrání stejných permutací

V obou ramenech se používá 14 stejných hashovaných dvojic permutací z uložených faktorů. Hodnoty jsou uložený výsledek jednotkového BTRANu a samostatný hustý vektor. Jde o vstup do samotného kopírování. Každá dvojice se měří 256× po zahřátí. Na obou výstupech se ověřují přesné bity po měřené dávce.

| Pořadí | Vstup | Reference (s) | Kandidát (s) | Změna součtu | Medián změn po stavech | Alokace |
|---|---|---:|---:|---:|---:|---:|
| RC | stored | 0.144645 | 0.100558 | -30.48 % | -30.05 % | 0 → 0 |
| RC | dense | 0.139784 | 0.096354 | -31.07 % | -29.02 % | 0 → 0 |
| CR | stored | 0.139736 | 0.144078 | +3.11 % | -26.62 % | 0 → 0 |
| CR | dense | 0.138168 | 0.101312 | -26.68 % | -29.64 % | 0 → 0 |

Přehrání izoluje dvě původní smyčky a jejich sloučenou verzi. Ve druhém pořadí rozhodla o celkovém čase uložených vstupů jediná výrazně pomalejší dávka. Zůstává v součtu. Úplné páry zahrnují i cenu kontroly vhodnosti, dříve synchronizovanou historii, stav CPU a změny optimalizace překladače. Dva páry jednoho modelu dovolují posoudit konzistenci směru, s omezenou přesností pro malé rozdíly celého řešení.
