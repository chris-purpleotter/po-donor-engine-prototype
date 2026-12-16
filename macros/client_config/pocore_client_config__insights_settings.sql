{#
  The Supporter Insights report settings: pocore_client_config__module('insights'), checked.
  Each dimension (name, label, optional section) is a column of the month-end snapshot, the person,
  or the client's people model. Bands live on columns, never here. At most 8 dimensions.
  Returns the settings with dimensions as {name, label, section, bands: [{label, value, sql}]}.
  "bands" is the dimension's known values in order; empty for a plain column (the report lists what it finds).
  section: who, giving or reach; default giving for month-end columns, else who.
#}

{% macro pocore_client_config__insights_settings() %}
    {%- set settings = pocore_client_config__module('insights') -%}
    {%- set band_columns = pocore_engine_config__bands() -%}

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
