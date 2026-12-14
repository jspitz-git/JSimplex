# Zachování hranice párové substituce U po výměně řádku FT

Párový FTRAN zachovává posunutou hranici pro odložené dělení i tehdy,
když při ověřené rotaci FT proběhne výměna s pracovním řádkem.
Rotace přesouvá sloupce spolu s jejich fyzickými diagonálními řádky.
Výměna změní koeficienty. Stávající obnova podle `f.support` a posledního
sloupce nebo obnova koncové části přepočítá dotčené diagonály a podle
nich může hranici zkrátit. Prodloužení nadále prověří nejvýše 64 položek.

Při nesouladu pivotu s ověřeným začátkem se použije dosavadní
konzervativní hranice. Zneplatnění cache nebo chybějící ověření
obslouží původní obnova a záložní substituce. Původní audit používá
původní výpočet a tolerance.

## Měření a kontrola práce

Dva obrácené páry na `medium.mps` při FT/240 zkrátily párovou substituci
U s výstupem o 38,82 s a 31,51 s (6,65 % a 5,34 %) a celé řešení
o 75,58 s a 36,23 s (1,91 % a 0,91 %). Podíl sloupců s odloženým
dělením vzrostl z přibližně 28,3 % na 83,7 %. Při obnově hranice
ubylo přibližně 8,04 milionu čtení a její samostatný čas klesl
v obou párech. Čas celé údržby pole a hranice se lišil nejvýše o 0,013 s.
[Celé běhy a nastavení](../ft-paired-upper-swap-boundary-full/README.md)

Změna se provádí při zveřejnění přírůstkové obnovy po jednom ověřeném
pivotu. Kontrola nepřidává průchody, kopie, řešení soustav ani uložená
pole. Používá stávající cache a pracovní vektory. Na 49 stavech se
stejnými pravými stranami jádro při přehrání nealokovalo. Celé řešení
bylo měřeno na `medium.mps` při FT/240.
[Přehrání na stejných stavech](../ft-paired-upper-swap-boundary-screen/README.md)

## Numerické ověření

Ověřovací skript porovnává výpočetní definici s oběma měřenými větvemi
a kontroluje otisky zdrojů, vstupu, nastavení i zpráv. Z měření
`medium.mps` přebírá certifikaci s 172 925 iteracemi, 744 refaktorizacemi
a 2 883 shodnými body trajektorie. Ověřuje také sedm nových běhů
řešiče na `afiro`, `sc50a` a `runtime.mps` a živý začátek
`medium.mps` s 2 400 pivoty a 25 bitovými porovnáními párového výstupu
a pracovních vektorů proti původní substituci.

```sh
python3 -B diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce/audit.py
```

[Záznam ověření](results/integration-verification.json) ·
[Předchozí manifest prototypu](previous-prototype.json)
