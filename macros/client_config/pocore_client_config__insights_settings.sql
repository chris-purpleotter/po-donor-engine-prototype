{#
  Settings for the Supporter Insights export (models/5__modules/optional/insights): the client's
  `module__insights` block over the defaults in pocore_client_config__module, then checked.
  Everything client-specific about the report lives here, in the client's dbt project, so the
  report tool itself stays client-agnostic.

    vars:
      po_core:
        module__insights:
          client_name: "Acme Foundation"
          window_days: 180          # 30, 90, 180 or 365: the cube's outcome window
          holdout_pct: 15           # for the detectable-lift estimate
          min_group_size: 5         # the report hides segments smaller than this
          dimensions:               # the "Try a different segment" checkboxes (v0.19.0: name, label, section)
            - {name: lifecycle_stage, label: "Lifecycle stage"}
            - {name: lifetime_giving_band, label: "Lifetime giving"}
            - {name: age_group, label: "Age", section: who}      # a column of the client's people model

  A dimension is a column of the person or month-end snapshot, or of the client's own people model.
  Bands live on columns, never here: the engine's band columns (first_gift_band, lifetime_giving_band,
  listed in order automatically, as are lifecycle_stage's stage labels) or a case expression in the
  client's conform model (its values listed alphabetically by the report).

  Returns the module's settings with `dimensions` replaced by checked entries:
    {'name', 'label', 'section', 'bands': [{'label', 'value', 'sql'}]}
  where bands (despite the name) are the dimension's known values in order: the label the report shows, the
  value the column holds (a lifecycle stage id; a band's label) and the SQL rule that selects it; empty for a
  plain column.
  section: who (who they are), giving (their giving), reach (how you reach them). Default: giving for
  month-end and rollup columns, who for everything else.
  At most 8 dimensions. Keep each to 8 values or fewer (a warn test counts them): every dimension
  multiplies the cube, and a cube close to one row per person is a list of individuals.
#}

{% macro pocore_client_config__insights_settings() %}
    {%- set settings = pocore_client_config__module('insights') -%}
    {%- set band_columns = pocore_engine_config__bands() -%}
    {%- set person_columns = pocore_columns__person() -%}

    {%- if settings.dimensions | length > 8 -%}
        {{ exceptions.raise_compiler_error("po_core: module__insights.dimensions has " ~ settings.dimensions | length ~ " entries; at most 8 (every dimension multiplies the report's data)") }}
    {%- endif -%}
    {%- set dims = [] -%}
    {%- set seen = [] -%}
    {%- for d in settings.dimensions -%}
        {%- if d is not mapping or not d.get('name') or not d.get('label') -%}
            {{ exceptions.raise_compiler_error("po_core: every insights dimension needs a name and a label: " ~ d) }}
        {%- endif -%}
        {%- for key in d -%}
            {%- if key == 'bands' -%}
                {{ exceptions.raise_compiler_error("po_core: insights dimension '" ~ d.name ~ "' has bands. Bands live on the column: an engine band column like lifetime_giving_band, or a case expression in your conform people model; list that column here instead.") }}
            {%- endif -%}
            {%- if key not in ['name', 'label', 'section'] -%}
                {{ exceptions.raise_compiler_error("po_core: insights dimension '" ~ d.name ~ "' has '" ~ key ~ "'; settings: name, label, section") }}
            {%- endif -%}
        {%- endfor -%}
        {%- if not modules.re.match('^[a-z_][a-z0-9_]*$', d.name) -%}
            {{ exceptions.raise_compiler_error("po_core: insights dimension name '" ~ d.name ~ "' must be lowercase snake_case") }}
        {%- endif -%}
        {%- if d.name in seen or d.name == 'period' -%}
            {{ exceptions.raise_compiler_error("po_core: insights dimension name '" ~ d.name ~ "' is used twice (or is reserved)") }}
        {%- endif -%}
        {%- do seen.append(d.name) -%}
        {%- set section = d.get('section', 'giving' if d.name in pocore_columns__person_month_end() else 'who') -%}
        {%- if section not in ['who', 'giving', 'reach'] -%}
            {{ exceptions.raise_compiler_error("po_core: insights dimension '" ~ d.name ~ "' section must be who, giving or reach; got '" ~ section ~ "'") }}
        {%- endif -%}
        {#- the checkbox values, in order, where the engine knows them: lifecycle stages (labels, rule on the
            stage id) and band columns (rule on the band label). Otherwise the report lists what it finds. -#}
        {%- set bands = [] -%}
        {%- if d.name == 'lifecycle_stage' -%}
            {%- for st in pocore_engine_config__lifecycle_stages() -%}
                {%- do bands.append({'label': st.label, 'value': st.id, 'sql': "lifecycle_stage = '" ~ st.id ~ "'"}) -%}
            {%- endfor -%}
        {%- elif d.name in band_columns and band_columns[d.name].bands -%}
            {%- for label in pocore_helpers__band_labels(band_columns[d.name].bands, band_columns[d.name].missing) -%}
                {%- do bands.append({'label': label, 'value': label, 'sql': d.name ~ " = '" ~ label | replace("'", "''") ~ "'"}) -%}
            {%- endfor -%}
        {%- endif -%}
        {%- do dims.append({'name': d.name, 'label': d.label, 'section': section, 'bands': bands}) -%}
    {%- endfor -%}
    {%- do settings.update({'dimensions': dims}) -%}

    {%- if (settings.window_days | int) not in pocore_engine_config__kpi_windows() -%}
        {{ exceptions.raise_compiler_error("po_core: insights.window_days must be one of " ~ pocore_engine_config__kpi_windows() ~ ", got " ~ settings.window_days) }}
    {%- endif -%}
    {{ return(settings) }}
{% endmacro %}
