# Intervaly mezi dosaženými sloupci při substituci Uᵀ

Řídký jednotkový BTRAN Float64 seřadí již nalezené fyzické identity
podle logického pořadí U. Tuto větev volí při nejvýše 128 dosažených
identitách a při nejvýše jedné identitě na 64 aktivních sloupců.
Přes intervaly bez dosažených sloupců projde přímo. Záporná diagonála
dá `−0.0`, kladná ponechá připravenou `+0.0`. Aktivní dosažené sloupce
se vyhodnotí se stejnými koeficienty a ve stejném pořadí.

Podmínky řídké větve, ověření diagonály, kontrola konečnosti po dělení,
původní záložní průchody a tolerance jsou převzaté z předchozího
prototypu. Dopad se omezuje na řídký jednotkový BTRAN s ověřenou
cache. Řazení pracuje v existující frontě a pro každou z nejvýše
128 identit provede jedno binární hledání ve zbytku seznamu. Revize
nenašla další plný průchod, další řešení s bází ani nové trvalé pole.
Původní průchod diagonálami se znaménky nul je stále součástí výpočtu.
Při cíleném přehrávání řídké i krátké záložní větve byly naměřeny
nulové alokace. Hustou záložní větev pokrývá cílený test bitové shody.
[Cílené měření Uᵀ](../ft-upper-sweep-search/README.md)


## Ověření

Celý běh `medium.mps` při FT/240 s refaktorizací při první výstraze
BTRANu skončil jako `OPTIMAL` a prošel původní certifikací. Zopakoval
172 925 iterací, 744 refaktorizací, bitově shodnou hodnotu cíle,
otisk primárního řešení a všech 2 883 zaznamenaných kontrolních bodů.
Primární a duální tolerance byly 10⁻⁷ a nulová 10⁻¹².
Audity `afiro`, `sc50a` a `runtime.mps` při FT/240 a audit
`runtime.mps` při FT/640 zopakovaly otisky numerických kontrol.
[Výsledky integrace](results/summary.json)

## Reprodukce

Spouštět z kořene repozitáře. Přejmenování štítku opakování umožní
další ověřovací běh bez přepsání existujících výsledků.

```sh
python3 diagnostics/ft-upper-gaps-integrated/reproduce/audit.py
JULIA_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 julia --startup-file=no --compiled-modules=existing --project=diagnostics/ft-ftran-history-integrated/snapshot diagnostics/ft-upper-gaps-integrated/reproduce/branch-check.jl
python3 diagnostics/ft-upper-gaps-integrated/run.py 2 medium-240-refactor:gaps:1
python3 diagnostics/ft-upper-gaps-integrated/run.py 3 sc50a-240-audit:gaps:1 afiro-240-audit:gaps:1 runtime-240-audit:gaps:1 runtime-640-audit:gaps:1
```
