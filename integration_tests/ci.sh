#!/usr/bin/env bash
# Everything CI checks, runnable locally: ./integration_tests/ci.sh (from anywhere). Stops at the first failure.
# Needs uv. DuckDB only: no warehouse, no credentials.
set -euo pipefail
cd "$(dirname "$0")"
dbt() { uv run --project .. dbt "$@" --profiles-dir .; }
python() { uv run --project .. python "$@"; }

echo "== 1. fixture build and tests (calendar fiscal year)"
dbt deps
dbt build --no-partial-parse

echo "== 2. saved queries give the hand-worked numbers"
dbt parse --no-partial-parse
python scripts/check_saved_queries.py --profiles-dir .

echo "== 3. design rules (names, metric placement, segment ids)"
python scripts/check_design_rules.py

echo "== 4. pocore-insights reads the fixture (when it sits next to the engine, or POCORE_INSIGHTS_DIR is set)"
insights_dir="${POCORE_INSIGHTS_DIR:-../../pocore-insights}"
if [ -f "$insights_dir/scripts/check_engine_fixture.py" ]; then
    PYTHONPATH="$insights_dir/src" python "$insights_dir/scripts/check_engine_fixture.py" .
else
    echo "skipped: no pocore-insights at $insights_dir"
fi

echo "== 5. the same fixture with an April fiscal year (calendar-year hand values excluded)"
dbt build --no-partial-parse --target april --vars '{fiscal_year_start_month: 4}' --exclude tag:calendar_fiscal_year

echo "== all checks passed"
