# Průzkum zrychlení aktuálního prototypu FT

## Výběr pro další testování

První kandidát je sdílení zápisů v historii samostatného i společného FTRANu. Používá hranice skupin, které si už drží BTRAN. Zůstává ověřit přenos úspory na výchozí FT/240 a na větší sadu modelů.

Samostatný kandidát pro porovnání konfigurací je interval 160. Přínos na `runtime.mps` zahrnuje změnu trajektorie a je potřeba ho posuzovat spolu s počtem refaktorizací a alokacemi.

Zkoušené změny kontrol reziduí a konečnosti ve screeningu nevykázaly opakovatelnou časovou úsporu.

## Srovnání na prvních 7 200 iteracích

`runtime.mps`, FT/640, stejný výchozí prototyp, jedno virtuální CPU a jedno vlákno Julie i BLAS. První série začala referencí, druhá běžela v opačném pořadí a končila referencí. Všech deset pokusů reprodukovalo otisk pivotů, flipů a vzorkovaných stavů včetně konce úseku. Zahřátí běželo mimo čas. Po odečtení vykázané kompilace zůstává v čase i presolve, GC a společný pozorovatel. Úsek 7 200 iterací nekončí certifikací celé úlohy.

| Varianta | Pár 1 (s) | Změna | Pár 2 (s) | Změna |
|---|---:|---:|---:|---:|
| Reference | 22,436 | – | 21,838 | – |
| Akumulace zápisů v historii obou FTRANů | 22,111 | -1,45 % | 22,138 | +1,37 % |
| Společné dělení u rezidua BTRANu | 22,502 | +0,30 % | 22,500 | +3,03 % |
| Vektorizace závěru kontroly rezidua směru | 22,421 | -0,07 % | 22,760 | +4,22 % |
| Bitová kontrola konečnosti a kladných vah | 22,914 | +2,13 % | 22,874 | +4,74 % |

## Samotná historie FTRANu

Dva obrácené průchody po 21 uložených faktorech FT/640. Každý blok přehrál historii 384krát s obnovou vstupu mimo měřený úsek. Obě větve vrátily stejné bity. Na jednom průchodu vzorkem obsahovala historie 785 281 položek a 8 635 skupin. Hranice skupin už obsahuje prototyp pro BTRAN. Úspora zápisů je rozdíl těchto dvou počtů na jeden průchod. Měření používá připravené skupiny a izoluje připravenou historii.

| Historie | Změna v páru 1 | Změna v páru 2 |
|---|---:|---:|
| Samostatný FTRAN | -70,94 % | -71,48 % |
| Společný FTRAN | -78,02 % | -79,12 % |

## Úplné běhy

Každá tabulka uvádí čerstvé páry reference → kandidát a kandidát → reference. Obě strany každého páru mají shodný výsledek a platný certifikát. Čas zahrnuje celé řešení po zahřátí.

### Akumulace zápisů v historii obou FTRANů při FT/640

| Pár | Reference → kandidát (s) | Změna | Alokace reference → kandidát |
|---|---:|---:|---:|
| 1 | 112,882 → 109,937 | -2,61 % | 193 374 493 → 193 374 494 |
| 2 | 112,578 → 109,495 | -2,74 % | 193 374 494 → 193 374 494 |

## Úplné numerické audity

- Akumulace zápisů v historii obou FTRANů zopakovala shodnou posloupnost pivotů, výsledky kontrol a finální certifikaci. Audit ověřil 32 692 jednotkových BTRANů.

## Interval refaktorizace 160

Stejný integrovaný prototyp běžel v pořadí 240, 160, 160, 240. Při 240 měl 29 944 iterací a 130 refaktorizací. Při 160 měl 27 395 iterací a 185 refaktorizací. Oba režimy skončily OPTIMAL s platným certifikátem za stejných tolerancí. Změna intervalu mění trajektorii, takže se porovnává doba řešení při dvou nastaveních.

| Pár | FT/240 → FT/160 (s) | Změna | Kumulativně alokováno (GB) |
|---|---:|---:|---:|
| 1 | 91,963 → 85,692 | -6,82 % | 15,96 → 18,73 |
| 2 | 93,479 → 86,099 | -7,90 % | 15,96 → 18,73 |

Podrobné časy zahřátí, kompilace, GC a údaje o paměti jsou v [souhrnu](summary.json).
