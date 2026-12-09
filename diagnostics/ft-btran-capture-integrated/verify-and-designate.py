"""Verify the integration, record the evidence and publish the prototype."""
from pathlib import Path
import json
import runpy


suite = Path(__file__).resolve().parent
h = runpy.run_path(str(suite / "reproduce/audit.py"))
root, results = h["ROOT"], h["R"]
experiment = h["EXPERIMENT"]
sha, toml, save = (h[k] for k in ("sha", "toml", "save"))
previous = h["REF"]
locks = h["acquire"]()
production = h["verify"]()

sources = suite / "sources.json"
launch_sources = results / "launch-sources.json"
launch = json.loads(launch_sources.read_text())
current_sources = json.loads(sources.read_text())
audit_source = str((suite / "reproduce/audit.py").relative_to(root))
assert launch[audit_source] == sha(results / "launch-audit.py")
assert current_sources == dict(launch, **{audit_source: sha(root / audit_source)})


def pin(path):
    return {"path": str(path.relative_to(root)), "sha256": sha(path)}


def outcome(name, checkout):
    p = results / f"{name}.toml"
    start = json.loads(p.with_suffix(".started.json").read_text())
    end = json.loads(p.with_suffix(".process.json").read_text())
    assert end["returncode"] == 0 and end["stop_reason"] is None
    for filename, digest in start["sources"].items():
        source = Path(filename)
        if source == sources and sha(source) != digest:
            source = launch_sources
        assert sha(source) == digest, filename
    assert "--project=" + str(checkout / "snapshot") in start["cmd"]
    if name != "stored-check":
        assert str(checkout / "reproduce/worker.jl") in start["cmd"]
    return toml(p), (start["started_monotonic_ns"], end["finished_monotonic_ns"], start["guest_cpu"]), start


def verify_timed(name):
    integrated = name.startswith("candidate")
    d, job, start = outcome(name, suite if integrated else h["PREVIOUS"])
    assert start["environment"] == previous["plain_environment"]
    old_runtime = toml(root / previous["reusable_audits"]["runtime"]["path"])
    assert all(d[k] == old_runtime[k] for k in h["base"].FINAL)
    assert d["mode"] == "plain" and not d["timed_audit"]
    assert d["paired_rhs_layout"]["interleaved"] and not d["paired_rhs_layout"]["simd"]
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"]
    assert d["original_certificate_last"] and d["original_certificate_true_calls"] > 0
    if integrated:
        assert d["capture_permutation"] == {"enabled": True, "calls": 0, "entries": 0}
    return d, job


stored, stored_job, start = outcome("stored-check", suite)
assert stored["passed"] and stored["states"] == 14
assert stored["capture_permutation"]["calls"] == 15
assert "190" in (results / "stored-check.log").read_text()
assert str(suite / "reproduce/capture-check.jl") in start["cmd"]
order = ("reference-1", "candidate-1", "candidate-2", "reference-2")
timed = {}
jobs = [stored_job]
timings = {}
for name in order:
    d, job = verify_timed(name)
    timed[name] = d
    timings[name] = {k: d[k] for k in ("seconds", "warmup_seconds", "gc_seconds",
                                      "compile_seconds", "allocated_bytes", "allocations", "peak_rss_bytes")}
    jobs.append(job)
assert all(jobs[i][1] < jobs[i+1][0] for i in range(1,4))
audits = {}
counts = {}
for model in ("afiro", "sc50a", "runtime"):
    name = f"audit-{model}"
    d, job, start = outcome(name, suite)
    jobs.append(job)
    path = results / f"{name}.toml"
    assert h["compare"](path, model) == d
    assert d["mode"] == "audit" and d["timed_audit"]
    counts[model] = d["capture_permutation"]
    audits[model] = {**pin(path), "recorded_variant": d["variant"], **{
        k: d[k] for k in ("input_sha256", "numerical_options", "core_options", "iterations",
                          "refactorizations", "objective_bits", "primal_sha256", "factory_counts")}}
jobs.sort()
assert len({job[2] for job in jobs}) == 1
assert all(a[1] < b[0] for a, b in zip(jobs, jobs[1:]))
pairs = []
for i, ordering in enumerate(("R-C", "C-R"), 1):
    r, c = (timings[f"{role}-{i}"]["seconds"] for role in ("reference", "candidate"))
    pairs.append(dict(pair=i, order=ordering, reference_seconds=r, candidate_seconds=c,
                      change_percent=100*(c/r-1)))
runtime = audits["runtime"]
assert runtime["iterations"] == 29944 and runtime["refactorizations"] == 130
assert counts["runtime"] == {"enabled": True, "calls": 29912, "entries": 673358552}
evidence = json.loads((experiment / "results/summary.json").read_text())
assert evidence["verified"]
verified = dict(passed=True, checked_utc=h["stamp"](), production_source_and_test_hashes=production,
                stored_factor_checks=190, stored_factors=14, timings=timings, timing_pairs=pairs,
                comparison_audits=counts, original_certificate=True, runtime=runtime,
                prior_instrumented_experiment=pin(experiment / "results/summary.json"),
                launch_sources=pin(launch_sources),
                desktop_environment="WSL ARM64, one guest CPU, one Julia/BLAS thread")
save(results / "final-verification.json", verified)
lines = ["# Integrace společného průchodu BTRANu do přímého FT", "",
         "Přímý FT načítá sloučený průchod ve svém běžném vstupním bodě. "
         "Jednotkový Float64 BTRAN použije sdílené čtení při splnění původních "
         "podmínek zachycení a kontrole rozměrů a vlastnictví vektorů. "
         "Výpočty Uᵀ a Lᵀ, přehrání historie a původní kontrola konečnosti zůstaly zachované. "
         "Audit má vlastní vstup do původního výpočtu.", "",
         "| Pár | Pořadí | Čas původního řešení (s) | Čas po integraci (s) | Změna |",
         "|---|---|---:|---:|---:|"]
for pair in pairs:
    lines.append(f"| {pair['pair']} | {pair['order']} | {pair['reference_seconds']:.4f} | "
                 f"{pair['candidate_seconds']:.4f} | {pair['change_percent']:+.2f} % |")
lines += ["", "Čtyři nové úplné běhy jsou bez vnitřních stopek. Načtení vstupu a "
          "zahřátí jsou mimo měřený čas, GC a opětovná kompilace uvnitř. "
          "Rozpad BTRANu pochází z dřívějšího experimentu, který použil instrumentaci "
          f"a zaznamenal změnu {evidence['percent']['btran'][0]:+.2f} % a "
          f"{evidence['percent']['btran'][1]:+.2f} %. Integrační páry měří pouze celé řešení.", "",
          "| Běh | Zahřátí (s) | GC (s) | JIT (ms) | Alokace | Alokované bajty | Max RSS MiB |",
          "|---|---:|---:|---:|---:|---:|---:|"]
for name in order:
    d = timings[name]
    lines.append(f"| {name} | {d['warmup_seconds']:.3f} | {d['gc_seconds']:.3f} | "
                 f"{d['compile_seconds']*1e3:.3f} | {d['allocations']:,} | {d['allocated_bytes']:,} | "
                 f"{d['peak_rss_bytes']/2**20:.1f} |")
lines += ["", "Kontrola 14 uložených faktorů ověřila 190 tvrzení včetně aliasu výstupu na spike, "
          "líné synchronizace historie a vypnutého režimu zachycení. Nové kandidátní audity "
          "afiro, sc50a i runtime se shodují s ověřeným experimentem ve výsledcích jednotkových "
          "BTRANů, pivotech, kontrolách reziduí, vzorkovaných stavech a konečném řešení. "
          "Všechny čtyři časované běhy runtime dosáhly OPTIMAL s 29 944 iteracemi, "
          "130 refaktorizacemi a platným původním certifikátem. Referenční audity byly převzaty "
          "po ověření hashů, vstupů a nastavení.", "",
          "Snímky dosažitelných pracovních polí ovlivňuje okamžik garbage collectoru. "
          "Porovnání auditu ukládá tyto tři hodnoty zvlášť. Změna nastala pouze v ověřovači po bězích, "
          "jeho původní verze i původní manifest zdrojů jsou uložené u výsledků.", "",
          "Kontrola práce a paměti našla odstraněná opakovaná čtení jednoho prvku a jeho "
          "indexu při každém vhodném BTRANu. Na runtime je to 673 358 552 čtení, "
          "zachování obou zápisů a stejný počet eliminací v historii. Přibyly jen konstantní "
          "kontroly rozměrů a aliasů u vhodné pravé strany. Průchod používá stávající pole "
          "a historii přehrává jednou jako původní cesta. Prototyp byl ověřen ve "
          "Float64 na uvedené konfiguraci. Čtyři časování jediného velkého vstupu mají omezenou "
          "přesnost pro celkovou změnu v řádu jednotek procent.", "",
          "Naměřené časy a nezměněné trajektorie z experimentu jsou uvedené v "
          "[protokolu experimentu](../../ft-btran-fused-capture/results/interpretation.md)."]
(results / "interpretation.md").write_text("\n".join(lines) + "\n")

current_path = root / "diagnostics/current-direct-ft.json"
archived = suite / "reproduce/reference.json"
assert current_path.read_bytes() == archived.read_bytes() or json.loads(current_path.read_text())["suite"] == str(suite.relative_to(root))
manifest = dict(previous)
def relocated(old_pin):
    old_path = root / old_pin["path"]
    return pin(suite / old_path.relative_to(h["PREVIOUS"]))

new_evidence = {name: pin(results / name) for name in ("final-verification.json", "interpretation.md")}
new_evidence["instrumented-capture-comparison"] = pin(experiment / "results/interpretation.md")
new_evidence["designator"] = pin(suite / "verify-and-designate.py")
new_evidence["launch-sources"] = pin(launch_sources)
new_evidence["launch-audit"] = pin(results / "launch-audit.py")
manifest.update(designated_utc=h["stamp"](),
    authorization="User: Je to sice málo, ale prosím o integraci do prototypu.",
    suite=str(suite.relative_to(root)),
    entrypoint=pin(suite / "reproduce/worker.jl"),
    working_project=str((suite / "snapshot").relative_to(root)),
    kernel_directory=str((suite / "kernel").relative_to(root)),
    source_manifests={name: pin(suite / name) for name in ("sources.json", "references.json")},
    candidate_definition=[relocated(p) for p in previous["candidate_definition"]] +
        [pin(suite / "reproduce/capture-permutation.jl")],
    reusable_audits=audits, evidence=new_evidence, previous_prototype=pin(archived),
    last_comparison={"scope": "fused FT BTRAN capture and history permutation",
        "instrumented_btran_percent": evidence["percent"]["btran"],
        "whole_solve_timing_run": True, "plain_integrated_pairs": pairs},
    new_numerical_runs=3)
save(current_path, manifest)
assert h["verify"]() == production
assert all(sha(root / p["path"]) == p["sha256"] for p in (
    manifest["entrypoint"], manifest["previous_prototype"], *manifest["source_manifests"].values(),
    *manifest["candidate_definition"], *manifest["evidence"].values(), *audits.values()))
print(json.dumps(verified, indent=2))
