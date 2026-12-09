# Seskupení historie FTRANu při FT/240

Referencí je aktuální přímý FT se seskupenou historií BTRANu. Kandidát používá stejné hranice skupin i při samostatném a společném FTRANu. Každá skupina zapisuje výsledek pro cílový řádek po poslední eliminaci. Sousední eliminace mají původní pořadí, koeficienty a aritmetiku. Zápis do právě čteného cíle tvoří samostatnou skupinu.

Float64, dual/steepest_edge, legacy, presolve, automatické škálování, FT/native s intervalem 240, jedno virtuální CPU a po jednom vlákně Julie i BLAS. Pro každý model běžely nové procesy v pořadí reference, kandidát, kandidát, reference. Časy v tabulce vždy uvádějí referenci před kandidátem. FTRAN zahrnuje celý samostatný a celý společný průchod včetně údržby skupin, čas celého řešení zahrnuje GC a stejné stopky v obou verzích. Čtení MPS a zahřátí jsou mimo něj.

| Model | Pár | Samostatný FTRAN (s) | Společný FTRAN (s) | FTRAN celkem (s) | Změna | Celé řešení (s) | Změna |
|---|---:|---:|---:|---:|---:|---:|---:|
| runtime | 1 | 11,416 → 10,586 | 9,597 → 9,697 | 21,013 → 20,282 | -3,48 % | 109,621 → 109,263 | -0,33 % |
| runtime | 2 | 11,445 → 10,839 | 9,711 → 9,343 | 21,157 → 20,182 | -4,61 % | 109,777 → 108,471 | -1,19 % |
| sc50a | 1 | 0,000033 → 0,000060 | 0,000034 → 0,000036 | 0,000067 → 0,000096 | +42,32 % | 0,002169 → 0,002084 | -3,95 % |
| sc50a | 2 | 0,000024 → 0,000025 | 0,000037 → 0,000035 | 0,000061 → 0,000060 | -2,29 % | 0,002125 → 0,002062 | -2,95 % |
| net12 | 1 | 0,096 → 0,097 | 1,603 → 1,540 | 1,699 → 1,636 | -3,67 % | 7,595 → 7,585 | -0,14 % |
| net12 | 2 | 0,098 → 0,093 | 1,648 → 1,517 | 1,747 → 1,610 | -7,80 % | 7,749 → 7,538 | -2,72 % |
| bab5 | 1 | 0,148 → 0,140 | 1,369 → 1,278 | 1,516 → 1,419 | -6,45 % | 10,822 → 10,555 | -2,47 % |
| bab5 | 2 | 0,149 → 0,139 | 1,375 → 1,289 | 1,523 → 1,429 | -6,22 % | 10,841 → 10,682 | -1,46 % |

## Numerické ověření a práce

Všechny časované běhy skončily OPTIMAL, s původní přípustností a platným certifikátem. U každého modelu souhlasí bity cíle, hash primárního řešení, iterace a refaktorizace. Samostatné audity potvrdily shodnou posloupnost pivotů a flipů, shodné vzorkované stavy a shodné výsledky kontrol. Referenční audity pro runtime a sc50a byly převzaty po ověření hashů, zdrojů, vstupů a nastavení. Pro net12 a bab5 vznikly audity obou variant.

| Model | Řádky × sloupce (nenuly) | Iterace | Refaktorizace | Jednotkové BTRANy ověřené auditem | Položky → zápisy v historii FTRANu | Nejvyšší kapacita skupin, reference → kandidát |
|---|---:|---:|---:|---:|---:|---:|
| runtime | 43 021 × 47 148 (277 210) | 29 944 | 130 | 29 912 | 740 156 405 → 10 671 722 | 21 888 → 21 888 B |
| sc50a | 50 × 48 (130) | 33 | 1 | 33 | 3 279 → 1 584 | 2 144 → 2 144 B |
| net12 | 14 021 × 14 115 (80 384) | 7 001 | 29 | 7 001 | 63 570 484 → 4 825 359 | 21 888 → 21 888 B |
| bab5 | 4 964 × 21 600 (155 520) | 15 241 | 64 | 15 241 | 63 464 420 → 5 027 782 | 21 888 → 21 888 B |

Počty v historii jsou z rozdílu mezi kandidátním a referenčním auditem. Audit zahrnuje i kontrolní průchody. Počty volání v časovaných bězích jsou v souhrnu. Kandidát přírůstkově připravuje skupiny ve stejném poli jako BTRAN.
Maximální kapacita pole souhlasila u všech modelů.
Audit `runtime` zaznamenal změnu počtu návštěv při sestavování hranic skupin o +1 681.
Časové odchylky na nejmenším modelu odpovídají měření krátkých úseků, jedno volání nebo jeden pár samy o sobě nestačí k závěru o rychlosti.

[Podrobné časy a alokace](summary.json) · [CSV obou párů](pairs.csv)
