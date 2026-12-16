# Přednačtení o 16 sloupců a čtveřice v párové substituci U

Na celém `medium.mps` při FT/240 byl kandidát rychlejší v obou párech.
Párová substituce U se v průměru zkrátila o 53,11 s (12,28 %) a celé
řešení o 60,88 s (1,61 %). Procentní změny průměrů jsou počítány
z nezaokrouhlených časů.

## Časy v sekundách

První pár běžel v pořadí reference → kandidát, druhý kandidát → reference.
Obě reference se měřily nově na prototypu `639ad5c0`. Všechna řešení
běžela jednotlivě na CPU 2 (ARM64, Julia 1.13.0, jedno vlákno Julie i BLAS).
Použita byla duální metoda se steepest edge a refaktorizací při první
výstraze monitoru BTRANu. Zahřívání 26,06 až 28,77 s je mimo čas řešení.
Kompilace během měření zabrala v každém běhu méně než 0,014 s.

| Část | Pár | Reference | Kandidát | Změna v s | Změna v % |
|---|---:|---:|---:|---:|---:|
| Sestupný průchod | 1 | 315,45 | 265,28 | −50,17 | −15,90 |
| Sestupný průchod | 2 | 325,59 | 267,18 | −58,41 | −17,94 |
| Párová substituce U s výstupem | 1 | 426,80 | 379,71 | −47,08 | −11,03 |
| Párová substituce U s výstupem | 2 | 438,02 | 378,89 | −59,13 | −13,50 |
| Celé řešení | 1 | 3 772,19 | 3 718,51 | −53,68 | −1,42 |
| Celé řešení | 2 | 3 803,97 | 3 735,89 | −68,08 | −1,79 |

Průměr na párové volání U klesl z 2,469 na 2,196 ms v prvním páru
a z 2,534 na 2,192 ms ve druhém. Sestupný průchod patří do času U.
Mimo něj se zbytek U změnil o +3,09 a −0,72 s. Čas celého řešení
po odečtení U se změnil o −6,60 a −8,96 s. Dva páry neumožňují spolehlivě
odlišit tento menší rozdíl od rozptylu běhů. Předchozí odhad úspory 53 s
v sestupném průchodu je blízko nyní naměřenému průměru 54,29 s.

Do času U počítáme všech 172 891 párových volání po přípravě pole
diagonál včetně adaptivního výstupu, obou pracovních vektorů, údržby
úseků a předání informace o rotaci. Samostatně měřená příprava pole
diagonál (2,30 až 2,34 s) je zahrnuta v celkovém čase řešení. Změna
se použila při 172 517 voláních s ověřeným počátečním úsekem.
Zbývajících 374 volání používá původní postup.

## Změna a kontroly

[Měřicí skript](worker.jl) v kandidátovi vybírá `trial!(Val(3),Val(16),…)`
ze [stejného jádra](kernel.jl) jako při předchozím střídání v živém
řešiči. Přednačtení se týká začátků polí indexů a hodnot sloupce vzdáleného
o 16 pozic ve směru sestupného průchodu. Vynechá prázdná pole a nepřekročí
hranici odložených dělení. Čtyři načtené členy téhož sloupce se aplikují
jednotlivě v původním pořadí. Zbytek se zpracuje po dvou a po jednom.
Kontrola diagonály a společné mapy, zacházení s nulami, tolerance i záložní
`physical!` zůstaly zachovány. Pokyny k přednačtení jsou určeny pro ARM64.
Přenos výsledků na jinou architekturu nebyl měřen.

Po kontrole otisků a nastavení prošly uložené audity reference. Před páry
prošlo 48 testů různých sloupců a na prvních 960 pivotech souhlasilo 16
bodů trajektorie a deset bitových kontrol obou výsledků i obou pracovních
vektorů. Ve čtyřech úplných bězích souhlasilo všech 2 883 bodů trajektorie,
monitor BTRANu, bity cíle, otisk primárního řešení, 172 925 iterací
a 744 refaktorizací. Všechny skončily optimálně s původní certifikací.

Nenašel jsem zbytečnou novou kopii, průchod ani trvale držené pole.
Přidanou práci tvoří přístup k budoucímu sloupci a dva pokyny k přednačtení
u způsobilých sloupců. Počet aritmetických operací se nemění. Cílené
testy včetně hustých sloupců a záložní cesty po zahřátí neukázaly alokace
jádra. V celém řešení se počet alokací změnil o +685 a +26 z přibližně
2,20 miliardy, objem o +40 512 a −28 464 bajtů z přibližně 343 GB.
Špičková rezidentní paměť byla v obou bězích kandidáta nižší.

## Podklady

[Souhrn](results/summary.json) ·
[Kontrola kandidáta](results/medium-prefetch16_four-0.validated.json) ·
[Reference 1](results/medium-reference-1.toml) ·
[Kandidát 1](results/medium-prefetch16_four-1.toml) ·
[Kandidát 2](results/medium-prefetch16_four-2.toml) ·
[Reference 2](results/medium-reference-2.toml)

Ověření uložených měření z kořene pracovní kopie na výchozím commitu

```sh
python3 -B diagnostics/ft-paired-upper-lookahead-full/run.py --verify
```
