# Převzetí bufferu první obnovy U v přímém FT

Při úspěšné refaktorizaci Float64 stejné dimenze lze převzít úložiště dřívějšího úplného seznamu aktivních sloupců U. Převzatý vektor se vyprázdní před původním převzetím ověřeného faktoru. Při původní první obnově se položky zapisují přímo do jeho kapacity. Počet kontrol diagonál ani pořadí numerických operací při substituci se tím nemění.

Hromadný zápis se použije pouze při původní certifikované obnově seznamu a znamének a pouze s dostatečnou kapacitou existujícího bufferu. Odmítnutí kvůli chybějící, nesprávně umístěné nebo nulové diagonále vrátí prázdný zneplatněný seznam původnímu algoritmu. Neúspěšná refaktorizace důsledně předchází převzetí úložiště. Částečný seznam, změna dimenze, jiná přesnost a ostatní cesty obnovy používají původní postup. Platnost znamének se vyhlásí v původním okamžiku jejich použití.

Převzetí stojí konstantní práci při úspěšné refaktorizaci a nepřidává trvale držený buffer. Samotná obnova používá původní lineární průchod a odstraňuje alokace růstu vektoru. Kontrola převzetí nepřidává plný průchod ani řešení soustavy. Při odmítnutí může vzniknout navíc částečný průchod, po kterém pokračuje původní obnova.

Na `medium.mps` při FT/240 se příprava U v měřených párech zkrátila o 7,11 s a 4,46 s. Celé řešení se zkrátilo o 18,91 s a 24,69 s a kumulativní alokace klesly o 6,98 GB v obou párech. Čtyři běhy prošly certifikací a shodly se v 172 925 iteracích, 744 refaktorizacích a 2 883 kontrolních bodech. Integrovaná verze navíc na `medium.mps` zopakovala prvních 2 400 pivotů a všech 40 kontrolních bodů s aktivní rychlou cestou. Numerická certifikace `medium.mps` vychází z měřeného kandidáta po kontrole shody přenesených výpočtů, zdrojů, nastavení a vstupu. [Měřené páry](../ft-upper-refresh-buffer-full/README.md)

Původní certifikace prošla také na přímém vstupu pro `afiro`, `sc50a` a `runtime.mps`, na obou režimech monitoru a na vstupu se záznamem trajektorie s `runtime.mps`. Tyto menší úlohy ověřují i průchod původními cestami, když hromadný zápis není způsobilý. Detailní audit ponechává původní porovnání kombinované obnovy i kontrolu přesného jednotkového BTRANu. Volba `FT_UPPER_BUFFER_STATS=1` zapne v běžném běhu počítání převzetí a hromadných obnov. [Záznam ověření](results/integration-verification.json)

## Ověření

Z kořene pracovní kopie lze ověřit uložené záznamy nezávisle na cestě kopie.

```sh
python3 -B diagnostics/ft-upper-refresh-buffer-integrated/reproduce/audit.py
julia --startup-file=no diagnostics/ft-upper-refresh-buffer-integrated/reproduce/branch-check.jl candidate plain
julia --startup-file=no diagnostics/ft-upper-refresh-buffer-integrated/reproduce/compare-live.jl candidate plain
```
