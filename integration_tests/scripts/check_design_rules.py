"""Check the design rules that can be read off the compiled project (DESIGN_pre_1_0.md). Run after `dbt parse` in
integration_tests:  ../.venv/bin/python scripts/check_design_rules.py
Exits 1 and lists every broken rule.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent          # integration_tests/
ENGINE = ROOT.parent
TYPES = "entity|event|snapshot|cohort|interval|bridge"
FINISHED = re.compile(rf"^pocore__({TYPES})__[a-z0-9]+(_[a-z0-9]+)*$")
INTERNAL = re.compile(r"^pocore_(input|base|rollup|admin)__[a-z0-9_]+$")
FOUNDATION = re.compile(rf"^foundation__({TYPES})__[a-z0-9]+(_[a-z0-9]+)*$")
VERSIONED = re.compile(r"_v[0-9]+$")

manifest = json.loads((ROOT / "target/manifest.json").read_text())
semantic = json.loads((ROOT / "target/semantic_manifest.json").read_text())
problems: list[str] = []

engine_models = {n["name"]: n for n in manifest["nodes"].values()
                 if n["resource_type"] == "model" and n["package_name"] == "po_core"}

# 1. Names: finished tables say their type; everything else is a known internal layer.
for name, node in engine_models.items():
    finished = "pocore_finished" in node["config"].get("tags", [])
    if finished and not FINISHED.match(name):
        problems.append(f"finished table {name}: not pocore__<type>__<grain> ({TYPES})")
    if not finished and not INTERNAL.match(name):
        problems.append(f"internal model {name}: not pocore_<input|base|rollup|admin>__<name>")

# 2. Reference foundation views mirror a finished table of the same type and grain.
for path in sorted((ENGINE / "integration_reference").glob("foundation__*.sql")):
    name = path.stem
    if not FOUNDATION.match(name):
        problems.append(f"reference view {name}: not foundation__<type>__<grain>")
    elif "pocore__" + name.removeprefix("foundation__") not in engine_models:
        problems.append(f"reference view {name}: no finished table pocore__{name.removeprefix('foundation__')}")

# 3. Every model entry in the engine's _schema.yml files names a model that exists.
for path in sorted((ENGINE / "models").rglob("*.yml")):
    for entry in (yaml.safe_load(path.read_text()) or {}).get("models") or []:
        if entry["name"] not in engine_models:
            problems.append(f"{path.relative_to(ENGINE)}: entry for missing model {entry['name']}")

# 4-6. Metric rules, by the type of the table each metric's numbers come from.
model_type = {}
for sm in semantic["semantic_models"]:
    match = re.match(rf"^(?:foundation|pocore)__({TYPES})__", sm["node_relation"]["alias"])
    model_type[sm["name"]] = match.group(1) if match else "client"
metrics = {m["name"]: m for m in semantic["metrics"]}


def homes(name: str) -> set[str]:
    """The semantic models a metric's numbers come from."""
    params = metrics[name]["type_params"]
    found = set()
    if params.get("metric_aggregation_params"):
        found.add(params["metric_aggregation_params"]["semantic_model"])
    if (params.get("cumulative_type_params") or {}).get("metric"):
        found |= homes(params["cumulative_type_params"]["metric"]["name"])
    for part in ("numerator", "denominator"):
        if params.get(part):
            found |= homes(params[part]["name"])
    for inner in params.get("metrics") or []:
        found |= homes(inner["name"])
    return found


for name, metric in metrics.items():
    sources = homes(name)
    if not sources:
        problems.append(f"metric {name}: can't tell which table it comes from (checker needs updating)")
    for source in sources:
        if model_type.get(source) in ("interval", "bridge"):
            problems.append(f"metric {name}: on {model_type[source]} table {source} (rule 3: no metrics there)")
    if metric["type"] == "cumulative" and any(model_type.get(s) != "event" for s in sources):
        problems.append(f"metric {name}: cumulative but not on an event table (rule 5)")
    if metric["type"] == "ratio":
        numerator, denominator = homes(metric["type_params"]["numerator"]["name"]), homes(metric["type_params"]["denominator"]["name"])
        if numerator != denominator:
            problems.append(f"ratio {name}: numerator from {sorted(numerator)}, denominator from {sorted(denominator)} (rule 4)")

# 7. Segment ids carry no version suffix.
for query in semantic.get("saved_queries", []):
    if query["name"].startswith("segment_") and VERSIONED.search(query["name"]):
        problems.append(f"saved query {query['name']}: segment ids have no _v<N> suffix")
for column in engine_models["pocore__snapshot__person_month_end"]["columns"]:
    if column.startswith("is_std_") and VERSIONED.search(column):
        problems.append(f"column {column}: segment ids have no _v<N> suffix")

if problems:
    print("Design rules broken:")
    for problem in problems:
        print("  " + problem)
    sys.exit(1)
print(f"Design rules OK ({len(engine_models)} engine models, {len(metrics)} metrics)")
