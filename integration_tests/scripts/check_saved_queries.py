"""Do the saved queries (and the report's own MetricFlow queries) give the hand-worked numbers? Run after `dbt build` in integration_tests, like
`mf validate-configs`:

  cd integration_tests && ../.venv/bin/dbt parse --profiles-dir . --no-partial-parse \
      && ../.venv/bin/python scripts/check_saved_queries.py --profiles-dir .

Each check in saved_query_expectations.yml runs a saved query, or a `query` (metrics, group_by, where: what the
report asks MetricFlow directly, e.g. the cube), through MetricFlow (optionally reshaped by its `sql`, where {sql}
is MetricFlow's SQL), runs it in the warehouse through dbt Core's adapter, and compares
the rows with the expected ones by key. Money to the cent, rates to 1e-9. A row the saved query returns that isn't
expected fails unless all its numbers are 0, or the check says `partial: true`.
A `macro` check calls an engine macro the way the report does (adapter.execute_macro) and compares its result
with `expect`: every key written there must match (lists item by item), others are ignored.
Checks whose saved query is switched off (module off) are skipped. Exits 1 on any mismatch.
"""
from __future__ import annotations

import argparse
import datetime
import decimal
import json
import sys
import tempfile
from pathlib import Path

import yaml

EXPECTATIONS = Path(__file__).resolve().parent.parent / "saved_query_expectations.yml"


def plain(value):
    """Values as comparable Python: numbers -> float, dates -> 'YYYY-MM-DD', booleans -> 'true'/'false'."""
    if value is None:
        return None
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, (int, float, decimal.Decimal)):
        return float(value)
    if isinstance(value, (datetime.date, datetime.datetime)):
        return value.isoformat()[:10]
    return str(value)


def key_of(value):
    value = plain(value)
    return f"{value:g}" if isinstance(value, float) else value


def compare(check, actual_rows):
    columns, keys = check["columns"], check["keys"]
    expected = {tuple(key_of(row[k]) for k in keys): row
                for row in (dict(zip(columns, values)) for values in check["rows"])}
    mismatches = []
    for actual in actual_rows:
        row_key = tuple(key_of(actual[k]) for k in keys)
        wanted = expected.pop(row_key, None)
        if wanted is None:
            numbers = [plain(actual[c]) for c in columns if c not in keys]
            if not check.get("partial") and any(isinstance(v, float) and v != 0 for v in numbers):
                mismatches.append((row_key, "not expected", {c: plain(actual[c]) for c in columns}))
            continue
        for column in columns:
            got, want = plain(actual[column]), plain(wanted[column])
            if isinstance(got, float) and isinstance(want, float):
                tolerance = 1e-9 if ("rate" in column or "retention" in column) else 0.005
                ok = abs(got - want) <= tolerance
            else:
                ok = got == want
            if not ok:
                mismatches.append((row_key, column, f"saved query={got} expected={want}"))
    for row_key in expected:
        mismatches.append((row_key, "missing from the saved query", None))
    status = "OK" if not mismatches else f"{len(mismatches)} MISMATCHES"
    print(f"{check.get('name') or check.get('saved_query')}: {len(check['rows'])} expected rows: {status}")
    for mismatch in mismatches[:10]:
        print("   ", mismatch)
    return not mismatches


def subset_mismatches(expected, actual, path=""):
    """Where `actual` differs from `expected`, comparing only what `expected` spells out."""
    if isinstance(expected, dict):
        if not isinstance(actual, dict):
            return [(path, expected, actual)]
        return [m for key, value in expected.items()
                for m in subset_mismatches(value, actual.get(key), f"{path}.{key}")]
    if isinstance(expected, list):
        if not isinstance(actual, list) or len(actual) != len(expected):
            return [(path, f"{len(expected)} items", actual)]
        return [m for i, (e, a) in enumerate(zip(expected, actual)) for m in subset_mismatches(e, a, f"{path}[{i}]")]
    if isinstance(expected, float) and isinstance(actual, (int, float)):
        return [] if abs(expected - actual) <= 1e-4 else [(path, expected, actual)]
    return [] if expected == actual else [(path, expected, actual)]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project-dir", default=".")
    parser.add_argument("--profiles-dir")
    parser.add_argument("--target")
    options = parser.parse_args()

    from dbt.cli.main import dbtRunner
    work = tempfile.mkdtemp(prefix="pocore-check-")
    args = ["parse", "--quiet", "--no-partial-parse", "--project-dir", str(Path(options.project_dir).resolve()),
            "--target-path", work]
    if options.profiles_dir:
        args += ["--profiles-dir", str(Path(options.profiles_dir).resolve())]
    if options.target:
        args += ["--target", options.target]
    parsed = dbtRunner().invoke(args)
    if not parsed.success:
        sys.exit(f"dbt parse failed: {parsed.exception}")
    manifest = parsed.result

    from dbt.adapters.factory import get_adapter_by_type
    from dbt.context.providers import generate_runtime_macro_context
    from dbt_metricflow.cli.dbt_connectors.adapter_backed_client import AdapterBackedSqlClient
    from metricflow.engine.metricflow_engine import MetricFlowEngine, MetricFlowQueryRequest
    from metricflow_semantics.model.dbt_manifest_parser import parse_manifest_from_dbt_generated_manifest
    from metricflow_semantics.model.semantic_manifest_lookup import SemanticManifestLookup

    adapter = get_adapter_by_type(manifest.metadata.adapter_type)
    adapter.set_macro_resolver(manifest)
    adapter.set_macro_context_generator(generate_runtime_macro_context)

    semantic_json = json.loads((Path(work) / "semantic_manifest.json").read_text())
    saved_queries = {query["name"] for query in semantic_json["saved_queries"]}
    engine = MetricFlowEngine(
        semantic_manifest_lookup=SemanticManifestLookup(
            parse_manifest_from_dbt_generated_manifest(manifest_json_string=json.dumps(semantic_json))),
        sql_client=AdapterBackedSqlClient(adapter))

    all_ok = True
    with adapter.connection_named("pocore-check"):
        for check in yaml.safe_load(EXPECTATIONS.read_text()):
            if "macro" in check:
                mismatches = subset_mismatches(check["expect"], adapter.execute_macro(check["macro"]))
                print(f"{check.get('name') or check['macro']}: {'OK' if not mismatches else f'{len(mismatches)} MISMATCHES'}")
                for mismatch in mismatches[:10]:
                    print("   ", mismatch)
                all_ok &= not mismatches
                continue
            if "query" in check:
                query = check["query"]
                request = MetricFlowQueryRequest.create(metric_names=query.get("metrics", []),
                                                        group_by_names=query.get("group_by", []),
                                                        where_constraints=query.get("where") or None)
            elif check["saved_query"] in saved_queries:
                request = MetricFlowQueryRequest.create(saved_query_name=check["saved_query"])
            else:
                print(f"{check.get('name') or check['saved_query']}: skipped (switched off)")
                continue
            sql = engine.explain(request).sql_statement.sql
            if check.get("sql"):
                sql = check["sql"].replace("{sql}", sql)
            _, table = adapter.execute(sql, auto_begin=True, fetch=True)
            all_ok &= compare(check, [dict(zip(table.column_names, row)) for row in table.rows])
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
