"""Summarize same-state reversed pairs without using the diagnostic solve time."""
import json
from pathlib import Path
import statistics
import sys

report = json.loads(Path(sys.argv[1]).read_text())
screen = report["upper_screen"]
samples = screen["samples"]
counts = {key: sum(s[key] for s in samples) for key in
          ("columns", "plus", "minus", "diagonal_only", "noncanonical", "different_map",
           "both", "first_only", "second_only", "neither", "entries", "structural", "lane_updates")}
assert screen["fixtures"] == 12 and len(samples) >= 40
assert counts["both"] + counts["first_only"] + counts["second_only"] + counts["neither"] == counts["columns"]
assert counts["entries"] <= counts["structural"]
assert all(s["reference_allocated_bytes"] == s["physical_allocated_bytes"] == 0 for s in samples)

pairs = []
for slot in range(2):
    ref = sum(s["reference_ns"][slot] for s in samples)
    trial = sum(s["physical_ns"][slot] for s in samples)
    repeats = sum(s["repeats"] for s in samples)
    ratios = [100*(s["physical_ns"][slot]/s["reference_ns"][slot]-1) for s in samples]
    pairs.append(dict(
        order=["reference", "physical"] if slot == 0 else ["physical", "reference"],
        reference_ms=ref/repeats/1e6, physical_ms=trial/repeats/1e6,
        delta_pct=100*(trial/ref-1), median_delta_pct=statistics.median(ratios),
        improved_states=sum(r < 0 for r in ratios)))

summary = dict(paired_calls=screen["paired_calls"], sample_count=len(samples), fixtures=screen["fixtures"],
               iterations=report["iterations"], refactorizations=report["refactorizations"],
               trace_records=report["trace_records"], trace_sha256=report["trace_sha256"],
               counts=counts, pairs=pairs)
print(json.dumps(summary, indent=2))
