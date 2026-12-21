# Příprava pravých stran s post_guard na celém medium.mps při FT/240

**Doporučuji zatím ponechat fixed.** Příprava s post_guard byla v obou
párech rychlejší, ale v obou případech trvalo celé řešení déle. Rozdíl
v přípravě se mezi páry lišil jen o 0,08 s. Rozdíl celkových časů
se mezi páry změnil o 31,52 s.

## Dva obrácené páry

Pořadí běhů bylo fixed, post_guard, post_guard, fixed. Všechny časy
jsou v sekundách. Příprava je součástí času celého řešení. Změny
jsou počítány z nezaokrouhlených hodnot jako kandidát minus reference.

| Pár | fixed příprava | post_guard příprava | Rozdíl | fixed celkem | post_guard celkem | Rozdíl |
|---|---:|---:|---:|---:|---:|---:|
| 1 | 70,07 | 58,48 | −11,58 | 3 648,48 | 3 704,12 | +55,64 |
| 2 | 69,93 | 58,26 | −11,67 | 3 672,07 | 3 696,19 | +24,12 |
| Průměr | 70,00 | 58,37 | −11,62 | 3 660,28 | 3 700,15 | +39,88 |

Příprava zlevnila z 404,86 na 337,62 µs na volání (−16,61 %).
Zbytek řešení byl v prvním páru o 67,22 s a ve druhém o 35,78 s
dražší, v průměru o 51,50 s. Celé řešení se tak prodloužilo
o 1,09 %. Rozdíl času úklidu paměti byl v průměru +3,16 s,
čas kompilace uvnitř měření byl u všech běhů pod 0,015 s.
Samostatné zahřátí trvalo 26,07 až 29,35 s a není zahrnuto v čase
řešení. Měření mimo přípravu sleduje pouze součet. Nelze z něj
určit, která část zdražila ani nakolik se projevil rozptyl mezi běhy.
Zvýšení počtu iterací lze vyloučit.

### Čas přípravy v průběhu řešení

V každém úseku uvádím průměr obou běhů v sekundách. Kladné úspory
v posledních dvou sloupcích udávají, kolik sekund kandidát ušetřil
v příslušném páru. Poslední úsek je kratší.

| Volání párového FTRANu | fixed | post_guard | Změna | Úspora 1 | Úspora 2 |
|---|---:|---:|---:|---:|---:|
| 1–24 000 | 8,408 | 6,466 | −23,10 % | 1,889 | 1,995 |
| 24 001–48 000 | 8,966 | 7,201 | −19,68 % | 1,686 | 1,843 |
| 48 001–72 000 | 9,156 | 7,392 | −19,26 % | 1,650 | 1,877 |
| 72 001–96 000 | 9,565 | 7,800 | −18,45 % | 1,853 | 1,676 |
| 96 001–120 000 | 9,880 | 8,286 | −16,14 % | 1,628 | 1,561 |
| 120 001–144 000 | 10,807 | 9,428 | −12,76 % | 1,478 | 1,279 |
| 144 001–168 000 | 10,993 | 9,827 | −10,61 % | 1,105 | 1,227 |
| 168 001–172 891 | 2,222 | 1,971 | −11,27 % | 0,295 | 0,206 |

## Podmínky a kontroly

- Aktuální prototyp na commitu `3ebc46b8`, Julia 1.13.0 na ARM64,
  CPU 2, jedno vlákno Julie a jedno vlákno BLAS, samostatné procesy
  bez souběhu. Duální simplex se steepest edge, přímý FT/240,
  monitor BTRANu v režimu refaktorizace při první výstraze.
  Primární i duální tolerance 10⁻⁷, nulová tolerance 10⁻¹².
- [Jádro](kernel.jl) je bitově shodné s [předchozím experimentem](../ft-paired-rhs-fixed-next-screen/kernel.jl).
  [Měřicí kód](timing.jl) zahrnuje do přípravy kontrolu způsobilosti
  i odhad hustoty. Post_guard zachovává obě násobení a u dvojice
  nul kontroluje zvlášť jejich znaménka. Ostatní výsledky procházejí
  dosavadní redukcí SIMD. U hustších vstupů se použije fixed.
  Původní vnější kontroly, záložní smyčka a cesta při dělení zůstaly.
- Ověřili jsme uložené referenční audity, otisky zdrojů, podkladů
  a modelu i nastavení. Každý pár má nově měřenou referenci.
  [Cílené testy](fixtures.jl) prošly včetně kontroly mezí a záložních
  cest. V samostatném běhu do 960 iterací se při každém volání
  shodovaly všechny bity výstupů, příznaky a počty s fixed.
  V měřených bězích se přímá porovnání polí neopakovala.
- Všechny čtyři běhy skončily OPTIMAL po 172 925 iteracích
  a 744 refaktorizacích. Shoduje se všech 2 883 uložených bodů
  průběhu, otisk primárního řešení i bity cíle (22 389 455,645278454).
  Vždy prošla závěrečná certifikace původní úlohy. Žádné selhání
  režimu, žádná změna backendu, žádný zásah monitoru.

## Práce a paměť

Přepínač v obou bězích zvolil smyčku post 172 593krát z 172 891
volání (99,83 %), ve 298 případech použil fixed. U této úlohy
před rozhodnutím čte nejvýše 1 024 dvojic navíc z 343 462 řádků.
U přípravy jsem nenašel zbytečný plný průchod, kopii, další řešení
soustavy ani novou trvale drženou paměť. Cílené testy měřily po
zahřátí nulu alokací pro řídké i husté vstupy. Celkový alokovaný
objem byl ve všech čtyřech řešeních přibližně 342,65 GB.
Měření nepřidává práci při aktualizaci FT ani při refaktorizaci.

[Výsledky obou párů](results/summary.json) včetně časů po úsecích
a úplných otisků lze z kořene ověřené pracovní kopie zkontrolovat
příkazem `python3 -B diagnostics/ft-paired-rhs-post-guard-full/run.py --verify`.
Pro nové měření je třeba zkopírovat skripty do prázdné složky
bez výsledků a spustit odtud skript run.py bez volby --verify
s pracovním adresářem v kořeni stejného projektu.
