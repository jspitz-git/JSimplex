# Sdílené čtení v historii BTRANu při FT/640

| Rozsah | Pár 1 R → C (s) | Změna | Pár 2 R → C (s) | Změna |
|---|---:|---:|---:|---:|
| Samotný průchod historií | 2.2686 → 1.6802 | -25.94 % | 2.2509 → 1.6938 | -24.75 % |
| Historie včetně přípravy | 2.2686 → 1.7076 | -24.73 % | 2.2509 → 1.7242 | -23.40 % |
| Celý BTRAN | 17.8034 → 18.6311 | +4.65 % | 17.9396 → 17.8367 | -0.57 % |
| Celé řešení | 121.0047 → 124.2384 | +2.67 % | 120.4487 → 121.9104 | +1.21 % |

Dva čerstvé páry měřené v pořadí R1 C1 C2 R2. V obou ramenech jsou stejné stopky. Doba historie je uvnitř doby BTRANu. Celý solve zahrnuje stopky a GC. Načtení MPS a zahřátí jsou mimo tento čas. Jedno virtuální CPU ARM64 WSL a jedno vlákno Julie i BLAS.

Příprava skupin zabrala 0.0274 a 0.0304 s.

Zásah je omezený na historii. Úsek Uᵀ včetně přípravy měl v obou párech časy R → C 9.810 → 11.161 s a 9.846 → 10.253 s. Počty volání Uᵀ a ostatní sledované počty se shodovaly.

Kandidát v každém časovaném běhu sdílel čtení na 34,494 BTRANech. Počet načtení v pracovním vektoru podle zdrojového kódu klesl z 1,740,349,014 na 19,948,905 o 98.85 %. Vyplnění skupin navštívilo 5,245,733 položek navíc při 55 změnách aktivního faktoru. Maximum kapacity pomocného vektoru bylo 49,200 bajtů. Jde o jedno znovupoužité pole s hranicemi. Identita vlastníka je slabá a reset ji zneplatňuje. Vlastní historie, pořadí aritmetiky, toleranční kontroly a okamžik návratu při NaN nebo Inf jsou v obou variantách stejné. Řídká větev použije původní záložní průchod po výsledku NaN či Inf.

| Běh | Zahřátí (s) | JIT v řešení (ms) | GC (s) | Alokace | Bajty | Max RSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| reference-1 | 32.547 | 3.884 | 2.688 | 193,374,441 | 12,749,490,656 | 2881.2 |
| candidate-1 | 31.760 | 3.737 | 2.814 | 193,374,501 | 12,749,875,168 | 2693.5 |
| candidate-2 | 30.610 | 4.750 | 2.723 | 193,374,501 | 12,749,906,464 | 2632.1 |
| reference-2 | 32.127 | 3.965 | 2.753 | 193,374,441 | 12,749,264,656 | 2869.7 |

Všechny časované běhy měly 32,728 iterací, 54 refaktorizací, shodné bity cíle i hash primálu, OPTIMAL a původní certifikát. Samostatný kandidátní audit porovnal 32,692 jednotkových BTRANů s původním výpočtem, včetně pracovních vektorů a zachyceného řádku. Nastavení a tolerance byly v rámci FT/640 stejné.

## Přehrání uložených historií

| Pořadí | Vstup | Kontrola konečnosti | Reference (s) | Kandidát (s) | Změna | Medián po stavech |
|---|---|---|---:|---:|---:|---:|
| RC | stored | guarded | 0.014460 | 0.013292 | -8.07 % | -0.60 % |
| RC | stored | native | 0.013715 | 0.010791 | -21.31 % | -4.87 % |
| RC | dense | guarded | 0.014953 | 0.013377 | -10.54 % | -4.23 % |
| RC | dense | native | 0.012979 | 0.011216 | -13.58 % | -5.99 % |
| CR | stored | guarded | 0.014940 | 0.012601 | -15.65 % | -8.23 % |
| CR | stored | native | 0.012774 | 0.010876 | -14.86 % | -5.91 % |
| CR | dense | guarded | 0.014683 | 0.013226 | -9.92 % | -5.32 % |
| CR | dense | native | 0.012848 | 0.010753 | -16.31 % | -4.76 % |

Každá historie se přehrála 128× na stejných pravých stranách včetně kopie vstupu. Hranice skupin se připravily před dávkou. Bity obou výstupů se porovnávaly s původní aritmetikou. Uložené faktory zachycují jiné stáří historie než úplné měření FT/640.

