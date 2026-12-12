"""Do the saved queries give the same numbers as the summary tables they replace? (Step 2 of
DESIGN_foundation_semantic.md. TEMPORARY: deleted in step 4 together with the summary tables.)

For each check: MetricFlow writes the saved query's SQL, the warehouse runs it and a select from the summary
table, and the rows are compared by key here. Counts and money must match to the cent, rates to 1e-9.
Runs through dbt Core's adapter, so the same checks run on the test DuckDB and on a client's warehouse:

  integration tests:  cd integration_tests && ../.venv/bin/python scripts/reconcile_saved_queries.py --profiles-dir .
  a client project:   .venv/bin/python dbt_packages/po_core/integration_tests/scripts/reconcile_saved_queries.py \
                          --project-dir . --profiles-dir profiles --target dev

Exits 1 on any mismatch. Checks whose saved query or table is switched off (module off) are skipped.
"""
from __future__ import annotations

import argparse
import datetime
import decimal
import json
import sys
import tempfile
from pathlib import Path

# saved query -> the summary table SQL ({name} = that model's relation), the keys (saved query column:
# table column), the numbers compared (saved query column: table column), and extra_ok: rows only in the
# saved query are fine (the table stops at a limit the saved query doesn't have).
CHECKS = [
    dict(
        saved_query="donor_file_by_year",
        # the table's first year has null last-year numbers; the saved query has 0 (people existed, nobody gave)
        table_sql="""select *, case when is_partial_year then null else overall_retention end as finished_overall_retention,
                            coalesce(last_year_total_donors, 0) as last_year_donors,
                            coalesce(last_year_new_donors, 0) as last_year_new,
                            coalesce(last_year_revenue, 0) as last_year_giving,
                            coalesce(last_year_same_period_donors, 0) as last_year_same_period_people,
                            coalesce(last_year_same_period_revenue, 0) as last_year_same_period_giving,
                            second_year_donors + continuing_donors + reactivated_second_year_donors as retained_donors
                     from {pocore__year}""",
        keys={"metric_time__fiscal_year": "fiscal_year"},
        columns={
            "person_fiscal_year__is_partial_year": "is_partial_year",
            "person_fiscal_year__has_full_history": "has_full_history",
            "person_fiscal_year__same_period_end_date__day": "same_period_end_date",
            "fiscal_year_donors": "total_donors",
            "fiscal_year_new_donors": "new_donors",
            "fiscal_year_reactivated_donors": "reactivated_donors",
            "fiscal_year_retained_donors": "retained_donors",
            "fiscal_year_last_year_donors": "last_year_donors",
            "fiscal_year_last_year_new_donors": "last_year_new",
            "fiscal_year_revenue": "revenue",
            "fiscal_year_last_year_revenue": "last_year_giving",
            "fiscal_year_same_period_donors": "same_period_donors",
            "fiscal_year_same_period_revenue": "same_period_revenue",
            "fiscal_year_last_year_same_period_donors": "last_year_same_period_people",
            "fiscal_year_last_year_same_period_revenue": "last_year_same_period_giving",
            "overall_retention": "finished_overall_retention",
        },
    ),
    # donor_movement_by_year is long (year x status x change); folded back to the table's columns in SQL
    dict(
        saved_query="donor_movement_by_year",
        name="donor_movement_by_year (by status)",
        saved_query_sql="""select metric_time__fiscal_year, person_fiscal_year__movement_status as movement_status,
                                  sum(fiscal_year_people) as people, sum(fiscal_year_revenue) as revenue
                           from ({sql}) as metricflow_query
                           where person_fiscal_year__movement_status
                                 in ('New', 'Second year', 'Continuing', 'Reactivated', 'Reactivated - second year', 'Lost')
                           group by 1, 2""",
        table_sql="""select fiscal_year, 'New' as movement_status, new_donors as people, revenue_new as revenue from {pocore__year}
                     union all select fiscal_year, 'Second year', second_year_donors, null from {pocore__year}
                     union all select fiscal_year, 'Continuing', continuing_donors, null from {pocore__year}
                     union all select fiscal_year, 'Reactivated', reactivated_donors, revenue_reactivated from {pocore__year}
                     union all select fiscal_year, 'Reactivated - second year', reactivated_second_year_donors, null from {pocore__year}
                     union all select fiscal_year, 'Lost', lost_donors, 0 from {pocore__year}""",
        keys={"metric_time__fiscal_year": "fiscal_year", "movement_status": "movement_status"},
        columns={"people": "people", "revenue": "revenue"},
        null_ok=True,   # the table has no revenue per retained status (only retained in total, next check)
    ),
    dict(
        saved_query="donor_movement_by_year",
        name="donor_movement_by_year (dollar bridge)",
        saved_query_sql="""select metric_time__fiscal_year, person_fiscal_year__giving_change as giving_change,
                                  sum(fiscal_year_people) as people, sum(fiscal_year_revenue_change) as revenue_change,
                                  sum(fiscal_year_revenue) as revenue
                           from ({sql}) as metricflow_query
                           where person_fiscal_year__giving_change is not null
                           group by 1, 2""",
        table_sql="""select fiscal_year, 'up' as giving_change, upgraded_donors as people, revenue_upgrade as revenue_change, null as revenue from {pocore__year}
                     union all select fiscal_year, 'same', same_donors, 0, null from {pocore__year}
                     union all select fiscal_year, 'down', downgraded_donors, -revenue_downgrade, null from {pocore__year}
                     union all select fiscal_year, 'stopped', lost_donors, -revenue_lost, 0 from {pocore__year}""",
        keys={"metric_time__fiscal_year": "fiscal_year", "giving_change": "giving_change"},
        columns={"people": "people", "revenue_change": "revenue_change", "revenue": "revenue"},
        null_ok=True,
    ),
    dict(
        saved_query="donor_movement_by_year",
        name="donor_movement_by_year (retained revenue)",
        saved_query_sql="""select metric_time__fiscal_year, sum(fiscal_year_revenue) as retained_revenue
                           from ({sql}) as metricflow_query
                           where person_fiscal_year__giving_change in ('up', 'same', 'down')
                           group by 1""",
        table_sql="select fiscal_year, revenue_retained from {pocore__year}",
        keys={"metric_time__fiscal_year": "fiscal_year"},
        columns={"retained_revenue": "revenue_retained"},
    ),
    dict(
        saved_query="monthly_donor_retention",
        table_sql="select * from {pocore__cohort_month__age}",
        keys={"person_sustainer_month__start_month__month": "cohort_month",
              "person_sustainer_month__month_number": "age_months"},
        columns={"sustainer_months_observed": "people_observed", "sustainer_months_giving": "people_giving",
                 "sustainer_month_revenue": "revenue", "sustainer_survival_rate": "survival_rate"},
    ),
    dict(
        saved_query="monthly_donor_retention_by_year",
        table_sql="""select *, case when age_months = 1 then people_started else 0 end as month_1_started
                     from {pocore__cohort__age}
                     where cohort_type = 'first_recurring' and people_observed > 0""",
        keys={"person_sustainer_month__start_month__fiscal_year": "cohort_year",
              "person_sustainer_month__month_number": "age_months"},
        columns={"sustainers_started": "month_1_started", "sustainer_months_observed": "people_observed",
                 "sustainer_months_giving": "people_giving", "sustainer_month_revenue": "revenue",
                 "sustainer_survival_rate": "survival_rate"},
        extra_ok=True,   # the table stops at module__cohort's longest horizon
    ),
    dict(
        saved_query="monthly_donor_retention_by_year_and_channel",
        table_sql="""select *, case when age_months = 1 then people_started else 0 end as month_1_started,
                            nullif(breakdown_value, 'unknown') as channel
                     from {pocore__cohort__age__breakdown}
                     where cohort_type = 'first_recurring' and breakdown_by = 'acquisition_channel'
                       and people_observed > 0""",
        keys={"person_sustainer_month__start_month__fiscal_year": "cohort_year",
              "person_sustainer_month__month_number": "age_months",
              "person__acquisition_channel": "channel"},
        columns={"sustainers_started": "month_1_started", "sustainer_months_observed": "people_observed",
                 "sustainer_months_giving": "people_giving", "sustainer_month_revenue": "revenue",
                 "sustainer_survival_rate": "survival_rate"},
        extra_ok=True,
    ),
    dict(
        saved_query="new_donor_value_by_age",
        table_sql="select * from {pocore__cohort__age} where cohort_type = 'first_gift'",
        keys={"person_donor_age__first_gift_date__fiscal_year": "cohort_year", "person_donor_age__age_months": "age_months"},
        columns={"cohort_donors": "people_started", "cohort_donors_observed": "people_observed",
                 "value_to_date": "value_to_date", "capped_value_to_date": "capped_value_to_date",
                 "second_gift_rate": "second_gift_rate"},
    ),
    dict(
        saved_query="new_donor_value_by_age_and_channel",
        table_sql="""select *, nullif(breakdown_value, 'unknown') as channel from {pocore__cohort__age__breakdown}
                     where cohort_type = 'first_gift' and breakdown_by = 'acquisition_channel'""",
        keys={"person_donor_age__first_gift_date__fiscal_year": "cohort_year", "person_donor_age__age_months": "age_months",
              "person__acquisition_channel": "channel"},
        columns={"cohort_donors": "people_started", "cohort_donors_observed": "people_observed",
                 "value_to_date": "value_to_date", "capped_value_to_date": "capped_value_to_date",
                 "second_gift_rate": "second_gift_rate"},
    ),
    dict(
        saved_query="one_time_donors_by_cohort_year",
        table_sql="select * from {pocore__cohort__year} where cohort_type = 'first_one_time'",
        keys={"person_fiscal_year__cohort_year": "cohort_year", "metric_time__fiscal_year": "fiscal_year"},
        columns={"person_fiscal_year__is_partial_year": "is_partial_year",
                 "fiscal_year_cohort_members": "cohort_size", "fiscal_year_donors": "total_donors",
                 "cohort_retention_rate": "pct_of_cohort"},
    ),
    dict(
        saved_query="channel_payback",
        table_sql="select * from {pocore__channel__payback}",
        keys={"channel_year__acquisition_channel": "acquisition_channel", "channel_year__recruiting_year": "recruiting_year"},
        columns={"channel_year__new_donors": "new_donors", "channel_year__cost_per_new_donor": "cost_per_new_donor", "channel_year__raised_per_donor_3m": "raised_per_donor_3m", "channel_year__raised_per_donor_6m": "raised_per_donor_6m", "channel_year__raised_per_donor_12m": "raised_per_donor_12m", "channel_year__raised_per_donor_24m": "raised_per_donor_24m", "channel_year__payback_months": "payback_months", "channel_year__months_finished": "months_finished"},
    ),
    dict(
        saved_query="experiment_results",
        table_sql="select * from {pocore__experiment}",
        keys={"experiment": "experiment_id"},
        columns={"experiment__experiment_label": "experiment_label", "experiment__measure": "measure", "experiment__window_days": "window_days", "experiment__intended_control_pct": "intended_control_pct", "experiment__test_people": "test_people", "experiment__control_people": "control_people", "experiment__control_share": "control_share", "experiment__is_finished": "is_finished", "experiment__test_rate": "test_rate", "experiment__control_rate": "control_rate", "experiment__rate_difference": "rate_difference", "experiment__difference_low": "difference_low", "experiment__difference_high": "difference_high", "experiment__result": "result", "experiment__extra_revenue": "extra_revenue", "experiment__test_gave_before_rate": "test_gave_before_rate", "experiment__control_gave_before_rate": "control_gave_before_rate", "experiment__is_split_as_intended": "is_split_as_intended", "experiment__is_balanced": "is_balanced", "experiment__is_trustworthy": "is_trustworthy",
                 "experiment__first_assigned_date__day": "first_assigned_date", "experiment__result_date__day": "result_date"},
    ),
    # The "Try a different group" cube: no saved query (its dimensions are the client's insights.dimensions, so the
    # report asks MetricFlow directly). Compared as totals per period; the periods are worked out here, as the
    # report will in step 3.
    dict(
        name="insights cube (MetricFlow query, totals per period)",
        query="cube",
        table_sql="""select period, sum(people) as people, sum(gave) as gave,
                            sum(revenue_givers) as revenue_givers, sum(revenue_nongivers) as revenue_nongivers
                     from {pocore_export__insights_cube} group by period""",
        keys={"period": "period"},
        columns={"people": "people", "gave": "gave", "revenue_givers": "revenue_givers",
                 "revenue_nongivers": "revenue_nongivers"},
    ),
    # The group trend: the report uses pocore__group__month only for which month-ends have a finished window
    # (is_primary_complete). That depends on the month-end and the group's window, not the group: is_complete_<N>d.
    dict(
        name="finished month-ends per window (MetricFlow query)",
        query="finished_month_ends",
        table_sql="""select distinct primary_window_days as window_days, month_end_date, is_primary_complete
                     from {pocore__group__month}""",
        keys={"window_days": "window_days", "month_end_date": "month_end_date"},
        columns={"is_complete": "is_primary_complete"},
        extra_ok=True,   # MetricFlow has every month-end; the table only those with group members
    ),
]


def finished_month_ends(fetch, engine, MetricFlowQueryRequest):
    """(window_days, month_end_date, is_complete) for every month-end and window, from MetricFlow."""
    out = []
    for window in (30, 90, 180, 365):
        request = MetricFlowQueryRequest.create(
            metric_names=["snapshot_people"],
            group_by_names=["person_month__month_end_date__day", f"person_month__is_complete_{window}d"])
        for row in fetch(engine.explain(request).sql_statement.sql):
            out.append({"window_days": window, "month_end_date": row["person_month__month_end_date__day"],
                        "is_complete": row[f"person_month__is_complete_{window}d"]})
    return out


def cube_query(window_days):
    """The month-end metrics behind the cube, by month-end, gave and window finished (population as the cube)."""
    return dict(
        metric_names=["snapshot_people", f"snapshot_revenue_{window_days}d"],
        group_by_names=["person_month__month_end_date__day", f"person_month__gave_{window_days}d",
                        f"person_month__is_complete_{window_days}d"],
        where_constraints=["{{ Dimension('person__person_type') }} = 'individual'",
                           "{{ Dimension('person__is_deceased') }} = false"])


def cube_periods(rows, window_days):
    """now = the latest month-end; recent = the 3 latest month-ends whose window has finished; same_season = 11-13
    months back, finished. Then people, gave and revenue of givers / non-givers per period."""
    def month_end(row):
        return datetime.date.fromisoformat(plain(row["person_month__month_end_date__day"]))
    latest = max(month_end(r) for r in rows)
    finished = sorted({month_end(r) for r in rows if plain(r[f"person_month__is_complete_{window_days}d"]) == "true"})
    recent = set(finished[-3:])
    out = {}
    for row in rows:
        date = month_end(row)
        months_back = (latest.year - date.year) * 12 + latest.month - date.month
        is_finished = plain(row[f"person_month__is_complete_{window_days}d"]) == "true"
        periods = (["now"] if months_back == 0 else []) + (["recent"] if date in recent else []) \
            + (["same_season"] if 11 <= months_back <= 13 and is_finished else [])
        gave = plain(row[f"person_month__gave_{window_days}d"]) == 1.0
        people, revenue = plain(row["snapshot_people"]) or 0.0, plain(row[f"snapshot_revenue_{window_days}d"]) or 0.0
        for period in periods:
            total = out.setdefault(period, {"period": period, "people": 0.0, "gave": 0.0,
                                            "revenue_givers": 0.0, "revenue_nongivers": 0.0})
            total["people"] += people
            total["gave"] += people if gave else 0.0
            total["revenue_givers" if gave else "revenue_nongivers"] += revenue
    return list(out.values())


def plain(value):
    """Warehouse values as comparable Python: numbers -> float, dates -> 'YYYY-MM-DD', booleans -> 'true'/'false'."""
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


def compare(check, mf_rows, table_rows):
    keys, columns = check["keys"], check["columns"]
    table_by_key = {tuple(key_of(row[t]) for t in keys.values()): row for row in table_rows}
    mismatches, matched = [], 0
    for mf_row in mf_rows:
        row_key = tuple(key_of(mf_row[m]) for m in keys)
        table_row = table_by_key.pop(row_key, None)
        if table_row is None:
            numbers = [plain(mf_row[c]) for c in columns]
            if not check.get("extra_ok") and any(isinstance(v, float) and v != 0 for v in numbers):
                mismatches.append((row_key, "only in the saved query", {c: plain(mf_row[c]) for c in columns}))
            continue
        for mf_column, table_column in columns.items():
            mf_value, table_value = plain(mf_row[mf_column]), plain(table_row[table_column])
            if table_value is None and check.get("null_ok"):
                continue
            if isinstance(mf_value, float) and isinstance(table_value, float):
                tolerance = 1e-9 if ("rate" in mf_column or "retention" in mf_column) else 0.005
                ok = abs(mf_value - table_value) <= tolerance
            else:
                ok = mf_value == table_value
            if not ok:
                mismatches.append((row_key, mf_column, f"saved query={mf_value} table={table_value}"))
        matched += 1
    for row_key, table_row in table_by_key.items():
        if any(isinstance(plain(table_row[c]), float) and plain(table_row[c]) != 0 for c in columns.values()):
            mismatches.append((row_key, "only in the table", {c: plain(table_row[c]) for c in columns.values()}))
    status = "MATCH" if not mismatches else f"{len(mismatches)} MISMATCHES"
    print(f"{check.get('name') or check['saved_query']}: {matched} rows x {len(columns)} values compared: {status}")
    for mismatch in mismatches[:10]:
        print("   ", mismatch)
    return not mismatches


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project-dir", default=".")
    parser.add_argument("--profiles-dir")
    parser.add_argument("--target")
    options = parser.parse_args()

    from dbt.cli.main import dbtRunner
    work = tempfile.mkdtemp(prefix="pocore-reconcile-")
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
    saved_queries = {q["name"] for q in semantic_json["saved_queries"]}
    engine = MetricFlowEngine(
        semantic_manifest_lookup=SemanticManifestLookup(
            parse_manifest_from_dbt_generated_manifest(manifest_json_string=json.dumps(semantic_json))),
        sql_client=AdapterBackedSqlClient(adapter))
    relations = {node.name: node.relation_name for node in manifest.nodes.values()
                 if node.resource_type == "model" and node.config.enabled and node.relation_name}

    def fetch(sql):
        _, table = adapter.execute(sql, auto_begin=True, fetch=True)
        return [dict(zip(table.column_names, row)) for row in table.rows]

    all_match = True
    with adapter.connection_named("pocore-reconcile"):
        # the cube's window, as the engine reads it (its default included)
        window_days = int(adapter.execute_macro("pocore_client_config__insights_settings")["window_days"])
        for check in CHECKS:
            if check.get("query") == "finished_month_ends":
                all_match &= compare(check, finished_month_ends(fetch, engine, MetricFlowQueryRequest),
                                     fetch(check["table_sql"].format(**relations)))
                continue
            if check.get("query") == "cube":
                try:
                    table_sql = check["table_sql"].format(**relations)
                except KeyError as missing:
                    print(f"{check['name']}: skipped ({missing} switched off)")
                    continue
                request = MetricFlowQueryRequest.create(**cube_query(window_days))
                mf_rows = cube_periods(fetch(engine.explain(request).sql_statement.sql), window_days)
                all_match &= compare(check, mf_rows, fetch(table_sql))
                continue
            if check["saved_query"] not in saved_queries:
                print(f"{check['saved_query']}: skipped (switched off)")
                continue
            try:
                table_sql = check["table_sql"].format(**relations)
            except KeyError as missing:
                print(f"{check['saved_query']}: skipped ({missing} switched off)")
                continue
            mf_sql = engine.explain(MetricFlowQueryRequest.create(saved_query_name=check["saved_query"])).sql_statement.sql
            if check.get("saved_query_sql"):
                mf_sql = check["saved_query_sql"].replace("{sql}", mf_sql)
            all_match &= compare(check, fetch(mf_sql), fetch(table_sql))
    sys.exit(0 if all_match else 1)


if __name__ == "__main__":
    main()
