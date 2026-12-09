# Zapojení skalárního proloženého FTRANu

Výchozí experimentální přímý FT používá skalární proložené pracovní pole
pro každou dvojici pravých stran. Tento krok navazuje na přehrání 14 stavů,
kde skalární proložení zkrátilo čas celého společného FTRANu o 2,62 %
a 5,46 %. U měřicího SIMD kandidáta byl přínos vůči stejnému uložení
smíšený, proto je SIMD součástí samostatného experimentu.

Převzali jsme referenční audity afiro, sc50a a runtime po ověření jejich
zdrojů, vstupů a nastavení. Nové audity proběhly jen pro kandidáta.

| Model | Status | Iterace | Refaktorizace | Proložená volání |
|---|---|---:|---:|---:|
| afiro | OPTIMAL | 9 | 1 | 9 |
| sc50a | OPTIMAL | 33 | 1 | 33 |
| runtime.mps | OPTIMAL | 29 944 | 130 | 18 517 |

Všechny modely prošly certifikací a kontrolou přípustnosti původního
modelu. Audit ověřil bitovou shodu obou pravých stran po L a U,
shodný počet a hash pivotů a flipů, výsledek kontrol, vzorkované stavy
a konečný výsledek. Zachoval se skutečný přímý nativní režim bez
fallbacku a původní kontrolní a numerické nastavení. Prošlo všech
117 porovnání polí s převzatými referencemi.

Cílená kontrola zahrnula 213 assertions. Ověřila 14 uložených stavů,
zpětné použití stejných vlastněných bufferů, nezávislost dvou stavů,
výstupy a platné předané spike, znaménka nul a původní cestu při aliasu.
V obyčejném režimu proběhla kontrola na uložených stavech 1, 8 a 14.
Zahřátá volání na všech třech stavech měla 0 alokací a 0 B; výstupy
souhlasily bitově.

V auditu runtime byl největší pozorovaný payload proložených polí
715 232 B na živý stav. Kód používá stávající stav společného FTRANu,
vlastní dvě pole a rozbaluje bity do původních pracovních vektorů při
konečné permutaci. Ověření se týká Float64 prototypu a těchto tří auditů.
Časové přínosy popisují předchozí přehrání; auditní časy zahrnují stínové
výpočty a nové časování celého solve neproběhlo.

Podrobnosti o práci a paměti jsou v review.md. Reprodukční kód, hash
vstupního bodu, nastavení a nové použitelné kandidátní audity jsou v
aktualizovaném manifestu aktuálního prototypu.
