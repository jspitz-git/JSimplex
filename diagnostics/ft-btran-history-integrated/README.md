# Seskupení historie BTRANu v prototypu přímého FT

`reproduce/worker.jl` používá seskupený zpětný průchod historií v řídké
i běžné větvi BTRANu. `reproduce/grouped-history.jl` buduje hranice skupin
přírůstkově pro aktivní cache řádků. Aritmetika, pořadí eliminací a záložní
průchod odpovídají předchozímu prototypu.

Příkazy pro nové běhy se spouštějí z kořene repozitáře s prázdným adresářem
`results`.

```sh
julia --startup-file=no diagnostics/ft-btran-history-integrated/reproduce/grouped-history-test.jl > diagnostics/ft-btran-history-integrated/results/kernel-test.log
python3 diagnostics/ft-btran-history-integrated/run.py audits
python3 diagnostics/ft-btran-history-integrated/run.py smoke
python3 diagnostics/ft-btran-history-integrated/run.py fixed
python3 diagnostics/ft-btran-history-integrated/verify-and-designate.py
```

Běžný vstup používá interval refaktorizace 240. Hodnotu 640 zvolí
`FT_REFACTOR_INTERVAL=640`. [Aktuální manifest](../current-direct-ft.json)
ukládá audity výchozího intervalu pod `reusable_audits` a audit
`runtime.mps` při FT/640 pod `runtime_interval_audits`. Ověřovací skript
po úspěšné kontrole běhů zapíše aktuální manifest.

[Protokol ověření](results/interpretation.md) uvádí výsledky i rozsah měření.
