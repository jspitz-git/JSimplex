# Ploché pole diagonál jednopoložkových sloupců v párové substituci U

Přímý prototyp FT `25edc99c`, `medium.mps`, FT/240, první
12 000 pivotů, CPU 2, ARM64 a jedno vlákno Julie i BLAS. Reference
je integrovaná párová substituce s jedinou kontrolou diagonály.

Pokus drží hodnoty konečných nenulových diagonál jednopoložkových
sloupců v jednom poli Float64 podle stabilního fyzického řádku.
Párový průchod stále dodržuje původní sestupné pořadí a provádí stejná
dělení. U ověřené položky může vynechat čtení objektu sloupce a
jeho polí koeficientů. Pro ostatní sloupce použije dosavadní
substituci. Platnost pole je vázaná na faktor, úložiště U, mapu,
stáří aktualizací a ověřený úplný seznam aktivních sloupců.

Přírůstková aktualizace pole může proběhnout pouze po existující
certifikované obnově podle `f.support` a posledního sloupce.
Používá stejné dotčené pozice. Ostatní obnovy zneplatní pole,
které se může znovu vytvořit po ověření faktoru a úplného seznamu.
Při neověřeném stavu zůstává původní párová substituce.

## Měření na shodných stavech

49 vzorků bylo odebráno po 247 voláních. Každá varianta se měřila
šestkrát v každém z dvojice obrácených pořadí. Před každým opakováním
byla obnovena stejná pravá strana. Jádra měla nulové alokace.

| Pořadí | Aktuální jádro (ms) | S polem diagonál (ms) | Změna | Rychlejší stavy |
|---|---:|---:|---:|---:|
| Reference → pole | 2,411 | 0,457 | −81,05 % | 49/49 |
| Pole → reference | 2,412 | 0,433 | −82,03 % | 49/49 |

Na 98,58 % navštívených sloupců ve vzorcích stačila položka v poli.
Pole mělo kapacitu 2 747 696 bajtů (8 bajtů na řádek). V diagnostickém běhu
vzniklo 113 plných sestavení přes 38,81 milionu položek a 11 887
přírůstkových obnov přes 109 696 položek, průměrně 9,23 na obnovu.
Kontroly připravenosti včetně sestavení trvaly celkem 0,300 s,
přírůstková údržba 0,009 s a kontrola platnosti při znečištění
0,008 s. Celkem je to přibližně 0,317 s za úsek.
Příprava a údržba jsou měřené zvlášť a leží mimo časy v tabulce.

Na všech vzorcích se obsah průběžně udržovaného pole bitově shodoval
s novým sestavením. Výsledky substituce se shodovaly ve všech 49
vzorcích a 12 syntetických případech. Ty zahrnují husté sloupce,
jinou mapu, prázdný sloupec, znaménkovou nulu a výjimečné diagonály.
V běhu s kandidátem zapnutým přímo v řešiči se pole použilo ve
všech 12 000 párových substitucích. Živý běh provedl 109 plných
sestavení a 11 892 přírůstkových obnov. Oba průchody zopakovaly všech
200 kontrolních bodů a 50 refaktorizací. Původní kontroly a tolerance
10⁻⁷ pro primární a duální přípustnost a 10⁻¹² pro nulovou toleranci
zůstaly zachované.

Výsledky popisují počáteční úsek a samotné jádro. Měření celého řešení
není součástí tohoto pokusu.

[Párová měření](results/summary.json) · [Ověření živého kandidáta](results/live-summary.json)
