# Seskupení historie FTRANu v prototypu přímého FT

Běžný vstup `reproduce/worker.jl` načte skupiny společné pro oba FTRANy i
BTRAN. `grouped-history.jl` obsahuje ověřené dopředné smyčky, `adaptive.jl`
je volá v samostatném FTRANu a `paired.jl` ve společném FTRANu. Záložní
cesty, kontrola numeriky a ostatní práce solveru vycházejí z předchozího
prototypu. Výchozí interval je 240, FT/640 se volí běžnou proměnnou prostředí.

Příkazy pro nové běhy se spouštějí z kořene repozitáře s čerstvými výsledky.

```sh
python3 diagnostics/ft-ftran-history-integrated/run.py first
python3 diagnostics/ft-ftran-history-integrated/run.py checks
python3 diagnostics/ft-ftran-history-integrated/run.py audits
python3 diagnostics/ft-ftran-history-integrated/verify-and-designate.py
```

[Protokol integrace](results/interpretation.md) uvádí kontroly běžného vstupu.
[Protokol měření](../ft-ftran-history-240/results/interpretation.md) obsahuje
časová srovnání shodných smyček na čtyřech modelech.

<a id="pasivní-monitor-korekcí-btranu"></a>

## Monitor korekcí BTRANu

Pro volitelnou diagnostiku použijte `reproduce/ft-monitor-worker.jl`.
Přebírá argumenty běžného vstupu ve tvaru
`candidate plain|audit model výstup.toml opakování`.
Běžný `reproduce/worker.jl` používá původní zkompilované metody bez
volání monitoru. Diagnostický vstup měří pouze hlavní řešení po zahřátí
a zapíše souhrn do sekce `btran_monitor` ve stejném výstupním TOMLu.

Proměnná `FT_BTRAN_MONITOR_MODE` volí režim před načtením řešiče.

- `passive` je výchozí režim. Výstrahu uloží a výpočet pokračuje.
- `refactor` použije při první výstraze každého cyklu standardní
  refaktorizaci po dokončení pivotu. Původní důvody refaktorizace mají
  přednost. Dokončené zásahy obsahuje seznam
  `btran_alarm_refactorizations`, včetně pivotu a stáří historie.

Volba režimu zachovává nastavený interval jako horní mez pro běžnou
refaktorizaci. Oba režimy používají původní kontroly a tolerance.

Každý zaznamenaný refaktorizační cyklus uvádí počet dokončených duálních
pivotů, počet těchto pivotů s korekčním BTRANem a počet skutečných volání
korekčního BTRANu v původní korekci pivotového řádku. Počítadlo volání
zahrnuje i pokusy bez následného dokončeného pivotu. Běžný BTRAN a
korekční FTRAN se do něj nezapočítávají.
První výstraha v cyklu nastane při alespoň 50 opravovaných pivotech
v klouzavém okně 100 pivotů. Každý 16. korekční BTRAN se časuje,
včetně započítání jeho volání při výjimce. Čas měří vlastní řešení
transponované soustavy. Výpočet rezidua a numerická kontrola stojí
mimo vzorek.

Příklad se zásahem na `runtime.mps` při FT/2560 z kořene repozitáře.
Pro pasivní běh nastavte `FT_BTRAN_MONITOR_MODE="passive"` nebo tuto
volbu vynechejte. Výstup musí mít novou cestu.

```sh
python3 - <<'PY'
import json
import os

with open("diagnostics/current-direct-ft.json") as f:
    ft = json.load(f)
env = {k: v for k, v in os.environ.items() if not k.startswith("FT_")}
env.update(ft["plain_environment"], FT_REFACTOR_INTERVAL="2560",
           FT_BTRAN_MONITOR_MODE="refactor")
worker = ft["suite"] + "/reproduce/ft-monitor-worker.jl"
os.execvpe("julia", ["julia", "--startup-file=no", "--compiled-modules=existing",
                    "-O1", "-g0", "--project=" + ft["working_project"],
                    worker, "candidate", "plain", "runtime",
                    "/tmp/runtime-ft-monitor.toml", "1"], env)
PY
```

Původní ověření pasivního monitoru na `runtime.mps` při FT/2560
dalo ve všech čtyřech bězích stejný certifikovaný výsledek po
43 407 iteracích a 19 refaktorizacích.
Oba běhy s monitorem zaznamenaly 43 137 duálních pivotů, 4 307
korekčních BTRANů, 261 vzorků a osm shodných výstrah. Audit `afiro`
při FT/240 prošel všemi 44 porovnáními včetně kontrol pivotů.

| Pořadí v páru | Bez monitoru | S monitorem | Změna |
| --- | ---: | ---: | ---: |
| Bez → s | 201,992 s | 212,645 s | +5,27 % |
| S → bez | 203,097 s | 201,210 s | −0,93 % |

Vypnutá diagnostika nevkládá volání do numerických metod a nealokuje
stav monitoru. Zapnutá přidává skalární práci na sledovaný pivot nebo
korekci, 100bajtové okno a souhrn na cyklus. Reset prochází pouze okno
a časování volá hodiny ve vybraných vzorcích. Monitor neprovádí další
řešení soustav, kopie vektorů ani průchody faktorem. Rozdíl alokací
v párech byl +281 448 B a −32 648 B. Páry neurčují soustavný nárůst
času ani alokací celé úlohy. [Ověřený souhrn](results/btran-monitor/summary.json)
obsahuje časy zahřátých řešení, alokace i souhrny jednotlivých cyklů.

```sh
julia --startup-file=no diagnostics/ft-ftran-history-integrated/reproduce/btran-monitor-test.jl
python3 diagnostics/ft-ftran-history-integrated/reproduce/run-btran-monitor.py test 2
python3 diagnostics/ft-ftran-history-integrated/reproduce/run-btran-monitor.py summarize
```

Společný vstup při ověření na `runtime.mps` při FT/2560 zopakoval
certifikované výsledky původních obou režimů. Pasivní režim měl 43 407
iterací a 19 refaktorizací. Režim `refactor` měl 36 958 iterací
a 22 refaktorizací, z nichž 13 vyvolal monitor v očekávaných pivotech.
Výběr režimu probíhá jednou před načtením řešiče. Pasivní cesta proto
používá stejné metody i paměť monitoru jako dříve.
[Výsledky ověření](results/monitor-modes/summary.json)

```sh
python3 diagnostics/ft-ftran-history-integrated/reproduce/verify-monitor-modes.py 2
python3 diagnostics/ft-ftran-history-integrated/reproduce/verify-monitor-modes.py verify
```
