# po_core

A dbt package that turns two tables, **people** and **gifts**, into tested donor analytics.
The engine is the same for every organisation. Your dbt project does two things: it reshapes
your sources into those two tables (the conform), and it copies the reference foundation and
semantic layer from `integration_reference/`.

```mermaid
flowchart LR
    S["Your sources"] --> C["Conform<br/>(your models)"]
    C --> P[("people")]
    C --> G[("gifts")]
    P --> E["po_core<br/>pocore__* tables"]
    G --> E
    E --> F["foundation__* views + MetricFlow<br/>(copied from integration_reference/)"]
```

## Using it

```yaml
# packages.yml
packages:
  - git: "<repo url>"
    revision: <tag>

# dbt_project.yml
vars:
  po_core:
    people_model: conform_people
    gifts_model: conform_gifts
    fiscal_year_start_month: 1
```

`dbt deps` and `dbt build`. Then copy `integration_reference/` into your project
(e.g. `models/foundation/`) and build again. Don't edit the copied `.sql` files. When a release
lists reference changes in `CHANGELOG.md`, replace the copied files.

The contract, the config vars and the rules are in [SPEC.md](SPEC.md).

## Testing

```sh
./integration_tests/ci.sh
```

This builds the DuckDB fixture twice (calendar fiscal year, then April), checks the saved-query
numbers against `saved_query_expectations.yml`, checks the naming and metric rules, and runs the
pocore-insights check if that repo sits next to this one.

## Reading the code

Read the models in folder order:

| folder | what it holds |
|---|---|
| `models/1__input` | `pocore_input__*`: your tables, typed and checked |
| `models/2__base` | `pocore_base__*`: one row per person, gift, touch, activity, with derived flags |
| `models/3__rollup` | `pocore_rollup__*`: month-end lookbacks and lookaheads |
| `models/4__finished`, `models/5__modules` | `pocore__<type>__<grain>`: the tables you query |
| `models/9__admin` | reconciliation and health |
| `integration_reference/` | foundation views, segments, metrics, saved queries |
| `integration_tests/` | the fixture: seeds with hand-worked people, and the tests that pin them |

The fixture seeds are the fastest way to see a rule: find the person, then the test that checks them.
