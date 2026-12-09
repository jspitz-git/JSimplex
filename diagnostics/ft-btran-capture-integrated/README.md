# Společný průchod v přímém FT

`reproduce/worker.jl` používá sdílené čtení výstupu Uᵀ v běžném
jednotkovém BTRANu. `reproduce/route.jl` připojí obě původní dokončovací
větve a `reproduce/capture-permutation.jl` zajišťuje společný zápis
do polí zachyceného řádku a historie. Audit volá i původní BTRAN.

Konfiguraci a hashe vstupních souborů uvádí aktuální manifest v nadřazené
složce. Předchozí manifest je uložen v `reproduce/reference.json`. Následující
příkazy se spouštějí z kořene repozitáře a pro nové běhy vyžadují čerstvé
výstupy. Ověřovací skript kontroluje existující výsledky před zápisem
adresáře prototypu do aktuálního manifestu.

```sh
python3 diagnostics/ft-btran-capture-integrated/run.py check
python3 diagnostics/ft-btran-capture-integrated/run.py
python3 diagnostics/ft-btran-capture-integrated/run.py audit
python3 diagnostics/ft-btran-capture-integrated/verify-and-designate.py
```
