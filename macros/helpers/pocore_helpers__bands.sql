{#
  Bands (v0.19.0): a column's values grouped into a few labelled buckets, defined once in config and
  turned into a <column>_band column wherever the column goes (segment rules, foundation, the report).

  A band list is either all values or all ranges:
      bands:
        - {label: "Online", values: ["Web", "Email Campaign"]}     # text: the exact values in the band
        - {label: "Other",  values: ["Event", "Partner"]}
      bands:
        - {label: "Under 50", max: 50}                             # numbers: min inclusive, max exclusive
        - {label: "50 to 69", min: 50, max: 70}
        - {label: "70+",      min: 70}
  Values matching no band (and nulls) get 'Not recorded'. Bands may not overlap: a value in two
  bands, or two ranges that overlap, stops the build.

    pocore_helpers__check_bands(owner, bands)   -> the bands, checked (owner names the column in errors)
    pocore_helpers__band_case(expr, bands, missing)   -> SQL: case ... end
    pocore_helpers__band_labels(bands, missing)       -> the labels in order, plus the missing label
  missing: the label for values in no band (default 'Not recorded'; an engine band column may name its own,
  e.g. first_gift_band's 'No gift yet').
#}

{% macro pocore_helpers__check_bands(owner, bands) %}
    {%- if bands is none or bands is string or bands | length == 0 -%}
        {{ exceptions.raise_compiler_error("po_core: bands for " ~ owner ~ " must be a list of {label, values} or {label, min, max}") }}
    {%- endif -%}
    {%- set kinds = [] -%}
    {%- set labels = [] -%}
    {%- set seen_values = [] -%}
    {%- set ranges = [] -%}
    {%- for b in bands -%}
        {%- if b is not mapping or not b.get('label') -%}
            {{ exceptions.raise_compiler_error("po_core: every band for " ~ owner ~ " needs a label: " ~ b) }}
        {%- endif -%}
        {%- for key in b -%}
            {%- if key not in ['label', 'values', 'min', 'max'] -%}
                {{ exceptions.raise_compiler_error("po_core: band '" ~ b.label ~ "' for " ~ owner ~ " has '" ~ key ~ "'; a band has label and either values or min/max") }}
            {%- endif -%}
        {%- endfor -%}
        {%- if b.label in labels or b.label == 'Not recorded' -%}
            {{ exceptions.raise_compiler_error("po_core: band label '" ~ b.label ~ "' for " ~ owner ~ " is used twice (or is the reserved 'Not recorded')") }}
        {%- endif -%}
        {%- do labels.append(b.label) -%}
        {%- if 'values' in b -%}
            {%- do kinds.append('values') -%}
            {%- if b['values'] is string or b['values'] | length == 0 -%}
                {{ exceptions.raise_compiler_error("po_core: band '" ~ b.label ~ "' for " ~ owner ~ ": values must be a non-empty list") }}
            {%- endif -%}
            {%- for v in b['values'] -%}
                {%- if v | string in seen_values -%}
                    {{ exceptions.raise_compiler_error("po_core: bands for " ~ owner ~ " overlap: '" ~ v ~ "' is in more than one band") }}
                {%- endif -%}
                {%- do seen_values.append(v | string) -%}
            {%- endfor -%}
        {%- elif 'min' in b or 'max' in b -%}
            {%- do kinds.append('range') -%}
            {%- set lo = b.get('min') -%}
            {%- set hi = b.get('max') -%}
            {%- if lo is not none and hi is not none and (lo | float) >= (hi | float) -%}
                {{ exceptions.raise_compiler_error("po_core: band '" ~ b.label ~ "' for " ~ owner ~ ": min must be below max") }}
            {%- endif -%}
            {%- for r in ranges -%}
                {%- set below = hi is not none and r.lo is not none and (hi | float) <= (r.lo | float) -%}
                {%- set above = lo is not none and r.hi is not none and (lo | float) >= (r.hi | float) -%}
                {%- if not below and not above -%}
                    {{ exceptions.raise_compiler_error("po_core: bands for " ~ owner ~ " overlap: '" ~ b.label ~ "' and '" ~ r.label ~ "'") }}
                {%- endif -%}
            {%- endfor -%}
            {%- do ranges.append({'label': b.label, 'lo': lo, 'hi': hi}) -%}
        {%- else -%}
            {{ exceptions.raise_compiler_error("po_core: band '" ~ b.label ~ "' for " ~ owner ~ " needs values, or min and/or max") }}
        {%- endif -%}
    {%- endfor -%}
    {%- if kinds | unique | list | length > 1 -%}
        {{ exceptions.raise_compiler_error("po_core: bands for " ~ owner ~ " mix values and ranges; use one kind") }}
    {%- endif -%}
    {{ return(bands) }}
{% endmacro %}

{#- One `when` per band, in config order. Value bands compare as text (so numeric codes match
    their quoted config values); range bands compare as numbers: min <= expr < max, either end
    optional. A null expr matches nothing and falls to `missing`. -#}
{% macro pocore_helpers__band_case(expr, bands, missing='Not recorded') -%}
    case
        {%- for b in bands %}
        {%- if 'values' in b %}
        when cast({{ expr }} as {{ dbt.type_string() }}) in ({% for v in b['values'] %}{{ pocore_helpers__string_literal(v | string) }}{% if not loop.last %}, {% endif %}{% endfor %})
        {%- else %}
        when {% if b.get('min') is not none %}{{ expr }} >= {{ b.min }}{% endif %}{% if b.get('min') is not none and b.get('max') is not none %} and {% endif %}{% if b.get('max') is not none %}{{ expr }} < {{ b.max }}{% endif %}
        {%- endif %}
            then {{ pocore_helpers__string_literal(b.label) }}
        {%- endfor %}
        else {{ pocore_helpers__string_literal(missing) }}
    end
{%- endmacro %}

{% macro pocore_helpers__band_labels(bands, missing='Not recorded') %}
    {%- set out = [] -%}
    {%- for b in bands -%}{%- do out.append(b.label) -%}{%- endfor -%}
    {%- do out.append(missing) -%}
    {{ return(out) }}
{% endmacro %}
