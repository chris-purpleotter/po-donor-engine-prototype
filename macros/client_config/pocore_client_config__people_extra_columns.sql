{#
  The client's extra person columns (var people_extra_columns), checked (v0.19.0). One form only:

      people_extra_columns:
        - name: giving_capacity              # -> attr_giving_capacity
        - name: age_group                    # -> attr_age_group
          bands:                             #    and attr_age_group_band (pocore_helpers__check_bands)
            - {label: "Under 35", values: ["18-24", "25-34"]}

  Adding a column is not showing it: these columns go to the foundation, group rules and SQL. A column
  appears in the Supporter Insights report only if it is listed in module__insights.dimensions.

    pocore_client_config__people_extra_columns()   -> [{name, bands (or none)}]
    pocore_client_config__people_attr_columns()    -> ['attr_giving_capacity', 'attr_age_group', 'attr_age_group_band']
    pocore_client_config__has_people_extra(name)   -> true when `name` is one of the extra columns
#}

{% macro pocore_client_config__people_extra_columns() %}
    {%- set out = [] -%}
    {%- set seen = [] -%}
    {%- for c in var('people_extra_columns') or [] -%}
        {%- if c is not mapping -%}
            {{ exceptions.raise_compiler_error("po_core: people_extra_columns entries are written '- name: " ~ c ~ "' (v0.19.0), optionally with bands; got '" ~ c ~ "'") }}
        {%- endif -%}
        {%- for key in c -%}
            {%- if key not in ['name', 'bands'] -%}
                {{ exceptions.raise_compiler_error("po_core: people_extra_columns entry '" ~ c.get('name') ~ "' has '" ~ key ~ "'; settings: name, bands") }}
            {%- endif -%}
        {%- endfor -%}
        {%- if not c.get('name') or not modules.re.match('^[a-z_][a-z0-9_]*$', c.name) -%}
            {{ exceptions.raise_compiler_error("po_core: every people_extra_columns entry needs a lowercase snake_case name: " ~ c) }}
        {%- endif -%}
        {%- if c.name in seen -%}
            {{ exceptions.raise_compiler_error("po_core: people_extra_columns lists '" ~ c.name ~ "' twice") }}
        {%- endif -%}
        {%- do seen.append(c.name) -%}
        {%- set bands = pocore_helpers__check_bands('people_extra_columns ' ~ c.name, c.bands) if c.get('bands') else none -%}
        {%- do out.append({'name': c.name, 'bands': bands}) -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}

{% macro pocore_client_config__people_attr_columns() %}
    {%- set out = [] -%}
    {%- for c in pocore_client_config__people_extra_columns() -%}
        {%- do out.append('attr_' ~ c.name) -%}
        {%- if c.bands -%}{%- do out.append('attr_' ~ c.name ~ '_band') -%}{%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}

{% macro pocore_client_config__has_people_extra(name) %}
    {%- for c in pocore_client_config__people_extra_columns() -%}
        {%- if c.name == name -%}{{ return(true) }}{%- endif -%}
    {%- endfor -%}
    {{ return(false) }}
{% endmacro %}
