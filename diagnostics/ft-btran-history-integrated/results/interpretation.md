# Integrace seskupení historie BTRANu

Aktuální prototyp používá sdílené načtení při obráceném přehrání historie BTRANu. Výpočet používá původní koeficienty a přesné pořadí eliminací. Zápis do vlastního čteného řádku rozdělí skupinu. Řídký průchod kontroluje každý výsledek a při výsledku NaN nebo Inf spustí původní záložní průchod. Výchozí interval je 240. Pro FT/640 slouží FT_REFACTOR_INTERVAL=640.

## Ověření runtime.mps a ostatních vstupů

Běžný solve při 640 trval 121,510 s a skončil OPTIMAL po 32 728 iteracích a 54 refaktorizacích s původní přípustností a platným certifikátem. Samostatný úplný audit porovnal všech 32 692 jednotkových BTRANů s původním výpočtem a reprodukoval pivoty, reziduální kontroly, vzorkované stavy a konečný výsledek připnutého experimentu. Audity při výchozím intervalu 240 se shodly pro runtime, afiro i sc50a. Prošlo 32 cílených testů a 190 kontrol na 14 uložených faktorech.

## Nové přehrání plných BTRANů

| Stav seznamu U | Pár | Původní (s) | Integrovaný (s) | Změna |
|---|---:|---:|---:|---:|
| Zahřátý | 1 | 1,881 | 1,783 | -5,19 % |
| Zahřátý | 2 | 1,806 | 1,768 | -2,09 % |
| Obnovený ze zachyceného stavu | 1 | 2,054 | 1,920 | -6,53 % |
| Obnovený ze zachyceného stavu | 2 | 2,004 | 1,954 | -2,49 % |

Měří se 256 BTRANů na stejných 21 zachycených stavech a pravých stranách, ve dvou obrácených párech běžných vstupních bodů. Stopky obalují jen jedno volání BTRANu, stav seznamu se podle režimu obnovuje před ním. Plné výstupy jsou bitově shodné se zachyceným řešením. Čas zachycených stavů zahrnuje teplé již připravené skupiny. Předchozí párová měření celého řešení zahrnují i přípravu skupin. Podrobnosti uvádí [CSV s alokacemi](fixed-pairs.csv) a [protokol předchozího experimentu](../../ft-btran-grouped-history/results/interpretation.md).

## Práce a paměť

Audit při 640 zaznamenal 1 740 349 014 položek historie a 19 948 905 společných načtení. Stav potřebuje jedno znovupoužité pole s kapacitou 49 200 B v maximu. Přírůstkové sestavení navštívilo 5 245 733 položek. Vlastník je slabá reference a reset cache skupiny zneplatní. Na BTRAN přibylo ověření vlastníka a prodloužení hranic po přírůstku historie. Jednotlivé koeficienty i oba původní pracovní vektory zůstaly na stávajících místech. Kontrola práce a paměti nenašla nový průchod rozměrem celé úlohy, nové řešení báze ani udržovanou kopii koeficientů. Počítadla běží v auditu.

