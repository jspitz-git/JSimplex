# Uchování vstupního spike v přímém FT

Tato verze zapíná [ověřené uchování spike](../ft-spike-retention-models/README.md)
od prvního pivotu v běžném vstupu i v obou režimech monitoru BTRANu.
Při převzetí již vypočteného výsledku pro steepest edge použije pomocný
krok volný slot, pokud by jeho původní volba vytlačila záznam pro
vstupující směr. Zachová původní posun kurzoru a původní kontrolu aliasace.

Záznam se při aktualizaci FT použije po kontrole identity a přesné
shody uloženého směru. Změněný směr, včetně opačného znaménka nuly,
použije původní rekonstrukci. Invalidace při změně faktoru, kontroly
pivotu, reziduí a certifikace vycházejí z připnutého předchůdce.
Primární a duální tolerance jsou 10⁻⁷ a nulová 10⁻¹².
Diagnostika monitoru nadále přijímá režimy `passive` a `refactor`.

Samotná změna přidává několik kontrol metadat na převzetí výsledku
pro steepest edge. Používá stávající dva sloty, žádný nový numerický
buffer a žádné další řešení soustavy ani průchod vektorem nebo faktorem.
Po zahřátí měla smyčka 1 024 pomocných převzetí nulovou alokaci
pro diagonální i hustý testovací faktor. Kontrola přesné shody směru
zůstává v původním výběru zdroje.

[Předchozí manifest](previous-prototype.json) je uložený v původní
podobě. Nové vstupy používají původní snímek Julie a jeho připnuté
zdroje. Běžný vstup i vstup s monitorem jsou uvedené v aktuálním manifestu.

## Ověření

Cílený test má 27 úspěšných kontrol. Původní varianta selhala v pěti
kontrolách zachování a převzetí spike. Čtyři nové audity na `afiro`,
`sc50a` a `runtime.mps` prošly původní certifikací. Na `runtime.mps`
se podařilo ochránit 5 961 spike při FT/240 a 5 915 při FT/640.
Původní auditor porovnal každý převzatý spike bitově s přípravou
pro stejný faktor, směr, pivot a toleranci.

Při FT/640 dosáhl běžný vstup a pasivní monitor stejných 31 945 iterací,
53 refaktorizací i stejného certifikovaného výsledku. Režim se zásahem
zopakoval dříve ověřenou trajektorii kandidáta s 31 565 iteracemi,
53 refaktorizacemi a výstrahou vedoucí k refaktorizaci po pivotu 23 307.

| Celé řešení runtime.mps při FT/240 | Reference | Integrace | Změna |
|---|---:|---:|---:|
| První pár | 99,066 s | 93,696 s | −5,4 % |
| Obrácený pár | 100,013 s | 92,040 s | −8,0 % |

Iterace se změnily z 29 944 na 30 440 a refaktorizace ze 130 na 131.
Kumulované alokace byly v obou párech přibližně o 0,90 GB nižší.
Páry měří celé řešení na jednom jádře a zahrnují práci na změněné
trajektorii. Změny na ostatních úlohách a intervalech jsou v
[dřívějších párech](../ft-spike-retention-models/README.md).
[Ověřené audity a časování](results/summary.json)

## Reprodukce

```sh
python3 diagnostics/ft-spike-retention-integrated/run.py
python3 diagnostics/ft-spike-retention-integrated/run.py summarize
python3 diagnostics/ft-spike-retention-integrated/reproduce/audit.py
```
