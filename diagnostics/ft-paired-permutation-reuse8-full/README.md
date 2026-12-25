# Převzetí pracovního vektoru L pro U na celém medium.mps při FT/240

V obou obrácených párech vyšla varianta **reuse8** rychleji. Proti aktuálnímu
prototypu fixed ušetřila v průměru 17,96 s při permutaci včetně zápisu spike
a 19,00 s v celém párovém FTRANu. Úspora celého řešení kolísala mezi
14,26 a 90,56 s. Průměrný rozdíl celkových časů nelze spolehlivě připsat
samotné permutaci.

## Výsledky

Časy jsou v sekundách. Permutace je součástí párového FTRANu, který je
součástí celého řešení. Řádky jsou v pořadí měření. Čas řešení obsahuje GC.
Zahřátí v délce 26,07 až 27,66 s je mimo měřený čas.

| Běh | Permutace se spike | Párový FTRAN | Mimo párový FTRAN | Celé řešení | Z toho GC |
|---|---:|---:|---:|---:|---:|
| 1. fixed | 63,586 | 534,740 | 3 035,567 | 3 570,307 | 139,542 |
| 1. reuse8 | 46,332 | 521,341 | 3 034,706 | 3 556,047 | 144,996 |
| 2. reuse8 | 46,469 | 520,950 | 3 052,133 | 3 573,083 | 140,308 |
| 2. fixed | 65,134 | 545,553 | 3 118,089 | 3 663,642 | 149,174 |

Změny vždy vyjadřují reuse8 minus fixed. Procenta jsou počítána z průměrných
časů před zaokrouhlením.

| Úsek | Průměr fixed | Průměr reuse8 | Změna 1. pár | Změna 2. pár | Průměrná změna | Změna v % |
|---|---:|---:|---:|---:|---:|---:|
| Permutace se spike | 64,36 | 46,40 | −17,25 | −18,67 | −17,96 | −27,90 % |
| Zbytek párového FTRANu | 475,79 | 474,74 | +3,85 | −5,94 | −1,04 | −0,22 % |
| Párový FTRAN | 540,15 | 521,15 | −13,40 | −24,60 | −19,00 | −3,52 % |
| Mimo párový FTRAN | 3 076,83 | 3 043,42 | −0,86 | −65,96 | −33,41 | −1,09 % |
| Celé řešení | 3 616,97 | 3 564,57 | −14,26 | −90,56 | −52,41 | −1,45 % |

Na volání klesl čas permutace z 372,26 na 268,38 µs a párového FTRANu
z 3 124,20 na 3 014,30 µs. Permutace byla rychlejší ve všech 16 oknech.
Párový FTRAN vyšel rychleji v 15 oknech. V prvním páru při voláních
48 001 až 72 000 zdražil o 0,24 s. Okna jsou navazující části čtyř běhů.

Celkové časy dvou referencí se lišily o 93,34 s, u kandidáta o 17,04 s.
V prvním páru připadá na vše mimo párový FTRAN rozdíl −0,86 s, ve druhém
−65,96 s. Rozdíl GC celého řešení byl v těchto párech +5,45 a −8,87 s.
Z pouhých dvou párů nelze odhadnout, kolik z rozdílu mimo párový FTRAN
by se opakovalo. Nejpřesvědčivější je úspora samotné permutace.

## Co se měřilo

- Výchozí prototyp `1b2158800db0c0a66439f0923009cf45440bb8c2`. Před měřením
  prošlo ověření [uložených auditů](results/ref.log) i [předchozího pokusu](results/ref-screen.log).
  V obou párech se časovala čerstvá reference. Kód kandidáta, testů a jejich
  spouštěcího skriptu odpovídá [uloženým otiskům](screen-checksums.json).
- Julia 1.13.0 ARM64, čtyři samostatné procesy postupně na jádře 2,
  jedno vlákno Julie i BLAS, stejné nastavení steepest edge, FT/240
  s refaktorizací při první výstraze BTRANu. Primární i duální tolerance
  zůstaly 10⁻⁷, nulová tolerance 10⁻¹².
- [Časovače](worker.jl) zahrnují v permutaci výběr cesty, všechny kontroly
  indexů a inverze, uložení spike, dokončení odložených zápisů, převzetí
  pracovního vektoru a případnou záložní cestu. Čas párového FTRANu začíná
  vstupem do těla PackedPair.kernel! a končí po závěrečné kontrole spike
  a uložení stavu před návratem. [Součty po oknech](timing.jl) dělí každé
  řešení na sedm úseků po 24 000 voláních a posledních 4 891 volání.
- [Kandidát](kernel.jl) používá variantu 5, reuse8. Ověřuje souvislost
  každé úplné osmice v obou mapách včetně vnitřních indexů, při nesouladu
  zpracuje jednotlivé řádky. Záporné nuly, konečnost a počty se kontrolují
  pro obě složky. Jen u rozdílných pozic se ukládá cílový index a původní
  dvojice. Zápisy do zdroje proběhnou po přečtení všech dat a ověření inverze.
  Při překročení limitu 1 024 rozdílů nebo neplatné inverzi zůstává k dispozici
  fixed nad původním vstupem. Zůstává i původní záložní uložení spike.
- Převzetí se použilo ve všech 172 891 voláních každého běhu reuse8.
  V těchto dvou řešeních nenastal návrat na fixed ani záložní čtení spike.
  Na modelech s četnými rozdíly map může být návrat dražší. U hustých
  vstupů byl v předchozí izolované zkoušce přínos záporný.
- Kontrola kódu nezjistila při úspěšném převzetí další úplný průchod,
  kopii celého vektoru ani nové řešení s bází. U nesouvislých osmic se
  mohou číst indexy dvakrát a při návratu může přibýt celý průchod.
  Odložené zápisy potřebují navíc 24 KiB dat na úlohu Julie, druhý
  pracovní vektor zůstává pro zálohu. Po zahřátí smyčka v cílených testech
  alokovala 0 B. Celé řešení každého režimu alokovalo souhrnně přibližně
  342,65 GB, podrobnosti jsou v [souhrnu](results/summary.json).

## Kontroly

Prošly cílené testy v [běžném](results/fixtures-0.log) i [auditním](results/fixtures-1.log)
režimu, včetně neplatných indexů, duplicit, porušení inverzní mapy
a překročení kapacity. V [kontrolním běhu](results/prefix.toml)
bylo při každém z 960 volání před U porovnáno bitové vyjádření obou
složek a spike se skalárním výpočtem, včetně počtů a příznaků.
Dodatečná kopie i toto porovnání byly v úplných bězích vypnuté.

Všechny čtyři běhy skončily OPTIMAL po 172 925 iteracích a 744 refaktorizacích.
Shodoval se [otisk všech pivotů](pivots.jl) včetně odcházející a vstupující
proměnné, řádku, stáří FT a bitů délek obou kroků. SHA-256 byl ve všech
bězích `f714a17aefc1bd599493ab3d4d42c44793dd559e40039c4103488e92938d2177`.
Záznamy pivotů v obou variantách využívají předem rezervovaných 14 MB.
Souhlasilo i všech 2 883 kontrolních bodů zaplnění U a primární nepřípustnosti,
stav monitoru bez časů, otisk primárního řešení, bity cíle
22 389 455,645278454 i původní závěrečná certifikace.

[Pořadí běhů](results/launch.log) · [Výpočet časů](analyze.py) · [Nezávislý přepočet](verify.py)

Ověření uložených podkladů bez nového řešení z kořene pracovní kopie
na commitu `1b215880`

```sh
python3 -B diagnostics/ft-paired-permutation-reuse8-full/verify.py
```
