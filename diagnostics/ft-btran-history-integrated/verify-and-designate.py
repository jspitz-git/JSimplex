"""Publish the verified integration as the current direct FT prototype."""
from pathlib import Path
import csv
import json
import runpy

s = Path(__file__).resolve().parent
m = runpy.run_path(str(s/"reproduce/audit.py"))
root,r,ref,previous = (m[k] for k in ("ROOT","R","REF","PREVIOUS"))
sha,save,toml = (m[k] for k in ("sha","save","toml"))
locks = m["acquire"]()
production = m["verify"]()
current = root/"diagnostics/current-direct-ft.json"
archived = s/"reproduce/reference.json"
assert current.read_bytes() == archived.read_bytes() or json.loads(current.read_text())["suite"] == str(s.relative_to(root))

experiment_source = (m["EXPERIMENT"]/"grouped.jl").read_text()
integrated_source = (s/"reproduce/grouped-history.jl").read_text()
assert experiment_source.split("const INDEX =",1)[0] == integrated_source.split("const AUDIT =",1)[0]


def pin(p):
    return dict(path=str(p.relative_to(root)),sha256=sha(p))


jobs = {}
def read(name,worker=None):
    p = r/f"{name}.toml"
    launched, ended = [json.loads(p.with_suffix(f".{suffix}.json").read_text())
                       for suffix in ("started","process")]
    assert ended["returncode"] == 0 and ended["stop_reason"] is None
    assert all(sha(Path(k))==v for k,v in launched["hashes"].items())
    if worker is not None:
        assert str(worker) in launched["cmd"]
    in_candidate = "--project="+str(s/"snapshot") in launched["cmd"]
    if name.startswith("fixed"):
        assert in_candidate == ("candidate" in name)
    else:
        assert in_candidate
    jobs[name] = (launched["start"], ended["end"], launched["cpu"])
    return toml(p), launched


def reusable(p, d):
    return {**pin(p),"recorded_variant":d["variant"],
        **{k:d[k] for k in ("input_sha256","numerical_options","core_options","iterations",
                            "refactorizations","objective_bits","primal_sha256","factory_counts")}}


audits = {}
extra = {}
checks = {}
worker = s/"reproduce/worker.jl"
for model,interval in (("runtime",640),("afiro",240),("sc50a",240),("runtime",240)):
    name = f"audit-{model}-{interval}"
    d, start = read(name,worker)
    p = r/f"{name}.toml"
    assert m["compare"](p,model,interval) == d
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["original_certificate_true_calls"] > 0
    assert start["environment"]["FT_REFACTOR_INTERVAL"] == str(interval)
    assert d["core_options"]["refactorization_interval"] == str(interval)
    checks[name] = {"iterations":d["iterations"],"refactors":d["refactorizations"],
                    "oracle_checked":d["unit_btran_oracle"]["checked"],"work":d["grouped_history"]}
    if interval == 640:
        extra["640"] = reusable(p,d)
    else:
        audits[model] = reusable(p,d)

plain, plain_launch = read("plain-runtime-640",worker)
assert plain_launch["environment"] == dict(ref["plain_environment"],FT_REFACTOR_INTERVAL="640")
assert all(plain[k] == toml(root/extra["640"]["path"])[k] for k in m["base"].FINAL)
assert plain["mode"] == "plain" and not plain["timed_audit"] and plain["grouped_history"]["enabled"]
assert plain["grouped_history"]["calls"] == 0
assert plain["original_primal_feasible"] and plain["original_certificate_last"]
assert plain["iterations"] == 32728 and plain["refactorizations"] == 54

stored,_ = read("stored-check",s/"reproduce/capture-check.jl")
assert stored["passed"] and stored["states"] == 14 and stored["capture_permutation"]["calls"] == 15
assert "190" in (r/"stored-check.log").read_text()
test_log = (r/"kernel-test.log").read_text()
assert "Group index ownership and reset" in test_log and "Reverse history with shared reads" in test_log
assert "27     27" in test_log and "5      5" in test_log

fixture = m["FIXED"]/"results/states/manifest.toml"
fixture_rows = {d["id"]:d for d in toml(fixture)["states"]}
assert len(fixture_rows) == 21
for d in fixture_rows.values():
    assert all(sha(Path(d[k+"_path"]))==d[k+"_sha256"] for k in ("state","output"))
order = ("fixed-reference-1","fixed-candidate-1","fixed-candidate-2","fixed-reference-2")
timed = {}
witness = {}
for name in order:
    role, repeat = name.split("-")[1:]
    checkout = previous if role == "reference" else s
    d, record = read(name,checkout/"reproduce/worker.jl")
    assert record["environment"] == dict(ref["plain_environment"],FT_REFACTOR_INTERVAL="640")
    assert d["passed"] and d["role"]==role and d["repeat"]==int(repeat)
    assert d["manifest_sha256"] == sha(fixture) and d["repeats"]==256
    rows = {(x["id"],x["mode"]):x for x in d["rows"]}
    assert len(rows) == len(d["rows"]) == 42
    assert set(rows)=={(i,mode) for i in fixture_rows for mode in ("warm","recorded")}
    for key,row in rows.items():
        assert row["seconds"] > 0 and row["compile_seconds"] == 0, (name,key)
        assert row["seconds"] <= row["wall_seconds"]
        assert row["kind"] == fixture_rows[key[0]]["kind"]
        sig = (row["rhs_sha256"],row["out_sha256"],row["terms"])
        assert witness.setdefault(key,sig) == sig
    timed[name]=rows
assert any(sig[2] > 0 for sig in witness.values())
assert len({j[2] for j in jobs.values()}) == 1
assert all(jobs[a][1] < jobs[b][0] for a,b in zip(order,order[1:]))
ordered = sorted(jobs.values())
assert all(a[1] < b[0] for a,b in zip(ordered,ordered[1:]))

pairs = []
for mode in ("warm","recorded"):
    for i in (1,2):
        a,b = ([row for key,row in timed[f"fixed-{role}-{i}"].items() if key[1]==mode]
               for role in ("reference","candidate"))
        a_time,b_time = (sum(row["seconds"] for row in group) for group in (a,b))
        pairs.append(dict(mode=mode,pair=i,reference_seconds=a_time,candidate_seconds=b_time,
                          delta_percent=100*(b_time/a_time-1),
                          allocations=[sum(row["allocations"] for row in group) for group in (a,b)],
                          bytes=[sum(row["bytes"] for row in group) for group in (a,b)]))
with (r/"fixed-pairs.csv").open("w",newline="") as file:
    writer = csv.writer(file)
    writer.writerow(("mode","pair","reference_seconds","candidate_seconds","delta_percent",
                     "reference_allocations","candidate_allocations","reference_bytes","candidate_bytes"))
    writer.writerows((p["mode"],p["pair"],p["reference_seconds"],p["candidate_seconds"],
                      p["delta_percent"],*p["allocations"],*p["bytes"]) for p in pairs)
w = checks["audit-runtime-640"]["work"]
assert w["original_reads"]==1740349014 and w["group_reads"]==19948905
assert checks["audit-runtime-640"]["oracle_checked"] == 32692
verified = dict(passed=True,checked_utc=m["stamp"](),production_hashes=production,
                kernel_tests=32,exact_group_kernel=True,stored_checks=190,fixed_states=21,fixed_pairs=pairs,
                plain_640_seconds=plain["seconds"],audits=checks)
save(r/"final-verification.json",verified)

def num(value):
    return f"{value:.3f}".replace(".",",")

def integer(value):
    return f"{value:,}".replace(",", " ")

lines = ["# Integrace seskupení historie BTRANu", "",
         "Aktuální prototyp používá sdílené načtení při obráceném přehrání historie BTRANu. "
         "Výpočet používá původní koeficienty a přesné pořadí eliminací. Zápis do vlastního "
         "čteného řádku rozdělí skupinu. Řídký průchod kontroluje každý výsledek a při "
         "výsledku NaN nebo Inf spustí původní záložní průchod. Výchozí interval je 240. "
         "Pro FT/640 slouží FT_REFACTOR_INTERVAL=640.", "",
         "## Ověření runtime.mps a ostatních vstupů", "",
         f"Běžný solve při 640 trval {num(plain['seconds'])} s a skončil OPTIMAL po "
         "32 728 iteracích a 54 refaktorizacích s původní přípustností a platným certifikátem. "
         "Samostatný úplný audit porovnal všech 32 692 jednotkových BTRANů s původním výpočtem "
         "a reprodukoval pivoty, reziduální kontroly, vzorkované stavy a konečný výsledek "
         "připnutého experimentu. Audity při výchozím intervalu 240 se shodly pro "
         "runtime, afiro i sc50a. Prošlo 32 cílených testů a 190 kontrol na 14 uložených faktorech.", "",
         "## Nové přehrání plných BTRANů", "",
         "| Stav seznamu U | Pár | Původní (s) | Integrovaný (s) | Změna |",
         "|---|---:|---:|---:|---:|"]
for p in pairs:
    mode="Zahřátý" if p["mode"]=="warm" else "Obnovený ze zachyceného stavu"
    change = f"{p['delta_percent']:+.2f}".replace(".", ",")
    lines.append(f"| {mode} | {p['pair']} | {num(p['reference_seconds'])} | {num(p['candidate_seconds'])} | "
                 f"{change} % |")
lines += ["", "Měří se 256 BTRANů na stejných 21 zachycených stavech a pravých stranách, "
          "ve dvou obrácených párech běžných vstupních bodů. Stopky obalují jen jedno "
          "volání BTRANu, stav seznamu se podle režimu obnovuje před ním. Plné výstupy "
          "jsou bitově shodné se zachyceným řešením. "
          "Čas zachycených stavů zahrnuje teplé již připravené skupiny. Předchozí "
          "párová měření celého řešení zahrnují i přípravu skupin. Podrobnosti uvádí "
          "[CSV s alokacemi](fixed-pairs.csv) a "
          "[protokol předchozího experimentu](../../ft-btran-grouped-history/results/interpretation.md).", "",
          "## Práce a paměť", "",
          f"Audit při 640 zaznamenal {integer(w['original_reads'])} položek historie a "
          f"{integer(w['group_reads'])} společných načtení. Stav potřebuje jedno znovupoužité "
          f"pole s kapacitou {integer(w['peak_group_capacity_bytes'])} B v maximu. "
          f"Přírůstkové sestavení navštívilo {integer(w['index_terms_scanned'])} položek. "
          "Vlastník je slabá reference a reset cache skupiny zneplatní. "
          "Na BTRAN přibylo ověření vlastníka a prodloužení hranic po přírůstku historie. "
          "Jednotlivé koeficienty i oba původní pracovní vektory zůstaly na stávajících místech. "
          "Kontrola práce a paměti nenašla nový průchod rozměrem celé úlohy, "
          "nové řešení báze ani udržovanou kopii koeficientů. Počítadla běží v auditu.", ""]
(r/"interpretation.md").write_text("\n".join(lines)+"\n")

evidence = {name:pin(r/name) for name in ("final-verification.json","interpretation.md","fixed-pairs.csv")}
evidence.update(grouped_experiment=pin(m["EXPERIMENT"]/"results/interpretation.md"),
                fixed_input_diagnosis=pin(m["FIXED"]/"results/interpretation.md"),
                designator=pin(s/"verify-and-designate.py"),
                fixed_replay=pin(s/"replay.jl"))
new = dict(ref)
definitions = [pin(s/(root/x["path"]).relative_to(previous)) for x in ref["candidate_definition"]]
new.update(designated_utc=m["stamp"](),
    authorization="User: integruj seskupení historie BTRANu do aktuálního prototypu FT",
    suite=str(s.relative_to(root)),entrypoint=pin(worker),
    working_project=str((s/"snapshot").relative_to(root)),
    kernel_directory=str((s/"kernel").relative_to(root)),
    source_manifests={name:pin(s/name) for name in ("sources.json","references.json")},
    candidate_definition=definitions+[pin(s/"reproduce/grouped-history.jl")],
    plain_environment=dict(ref["plain_environment"],FT_REFACTOR_INTERVAL="240"),
    reusable_audits=audits,runtime_interval_audits=extra,evidence=evidence,
    previous_prototype=pin(archived),previous_whole_solve_comparison=ref["last_comparison"],
    last_comparison=dict(scope="fixed FT/640 BTRAN inputs, integrated grouped history",plain_frozen_pairs=pairs,
                         whole_solve_timing_run=False,plain_640_validation_seconds=plain["seconds"]),
    scope="Isolated Float64 direct FT / native240 default and native640 verified / dual steepest_edge / legacy / presolve / scaling auto.",
    new_numerical_runs=5)
save(current,new)
assert all(sha(root/p["path"]) == p["sha256"] for p in (
    new["entrypoint"],new["previous_prototype"],*new["source_manifests"].values(),
    *new["candidate_definition"],*new["evidence"].values(),*audits.values(),*extra.values()))
print(json.dumps(verified,indent=2))
