# Adaptivní souvislé úseky v párové substituci U

Přímý FT používá souvislé úseky při odloženém dělení se zápisem obou
výsledků a obou pracovních vektorů. Přepínač pracuje ve všech třech
vstupech prototypu. Žádné nové nastavení není potřeba.

## Kdy se úseky použijí

Prvních 15 párových volání po zahřátí používá původní smyčku.
[Klouzavé okno](../ft-paired-upper-adaptive-spans/adaptive.jl) obsahuje
16 délek ověřeného počátečního úseku včetně aktuálního volání.
Při průměru alespoň 4 096 se přímá indexace zapne a při průměru
pod 2 048 se vypne. Bez odloženého dělení vstupuje do okna nula.
Při refaktorizaci okno pokračuje. Při novém řešení se vynuluje.

[Správa úseků](reproduce/output.jl) při změně režimu zruší platnost
evidence i potvrzení poslední rotace. Vypnutá větev údaje neudržuje.
Při opětovném použití se seznam sestaví z obou aktuálních permutací.
Přírůstková změna vyžaduje stejnou dvojici vlastníků permutací, jedinou
navazující aktualizaci a potvrzenou rotaci se shodným pivotem a koncovými
indexy. V ostatních případech se změněná evidence obnovuje úplně.

Přímé indexování vyžaduje alespoň osm po sobě jdoucích fyzických
i výstupních indexů, včetně případného zkrácení na ověřenou hranici.
Kratší úseky a vypnutý režim zachovávají indexaci přes permutace.
[Zapojení do substituce](reproduce/loader.jl) ponechává kontrolu
diagonál, sestupné pořadí substituce, dělení Float64 a původní záložní
cestu při prázdném začátku, auditu nebo nezpůsobilém poli diagonál.
Nastavení řešiče a tolerance se nemění. Stav patří jednomu řešení
v procesu, stejně jako pole diagonál.

## Práce, paměť a měření

Aktualizace okna má konstantní cenu, 128 bajtů dat a několik skalárů.
V testu nealokovala, stejně jako vlastní zápis. Přepínač nepřidává
řešení soustav, kopírování pracovních vektorů ani sken celé permutace
při každém rozhodnutí. Úplná obnova jednou projde obě permutace.
Potvrzená rotace může vyžadovat průchod a posun části pole úseků.
Kapacita pole se při vypnutí ponechá pro další použití. Na `medium.mps`
dosáhla 4 093,5 KiB. Další zbytečné průchody ani kopie jsem nezjistil.

Ve [dvou obrácených párech před integrací](../ft-paired-upper-adaptive-spans/README.md)
na `medium.mps` při FT/240 se přepínač šestkrát zapnul a pětkrát vypnul.
Dělení s výstupem po odečtení údržby ušetřilo 15,98 a 15,13 s.
Celá párová fáze U včetně přepínače se zkrátila o 7,16 a 20,47 s.
Zkrácení celého řešení o 1,95 a 45,49 s mělo značný rozptyl.
Na `air04` nevznikla žádná evidence úseků. V integrovaném prototypu
nejsou měřicí časovače. Sekce `adaptive_spans` ve výsledku obsahuje
prahy, počty zapnutí a vypnutí a závěrečný stav.

## Ověření

Z kořene pracovní kopie lze ověřit [uložené audity](results/integration-verification.json).

```sh
python3 -B diagnostics/ft-paired-upper-adaptive-spans-integrated/reproduce/audit.py
```

Ověření kontroluje [předchozí manifest](previous-prototype.json),
výpočetní definice proti měřenému kandidátovi, otisky, nastavení,
vstupy a všech 20 celých běhů FT/240. Úplná certifikace `medium.mps`
pochází z těchto běhů. Nové vstupy ověřuje sedm celých řešení a začátek
`medium.mps` do 2 400 pivotů. Ten zachovává přepínač i při vložení
25 bitových porovnání s původním výpočtem. Při běžném průběžném auditu
zůstává původní větev bez odloženého dělení.
