{#
  Bands: a column's values grouped into a few labelled buckets. Used for the engine's own band columns, listed
  in pocore_engine_config__bands (a client's bands are a case expression in their conform model instead).

  A band is either a list of values or a range:
      {label: "Online", values: ["Web", "Email Campaign"]}     # text: the exact values in the band
      {label: "50 to 69", min: 50, max: 70}                    # numbers: min inclusive, max exclusive
  Values matching no band (and nulls) get the missing label.

    pocore_helpers__band_case(expr, bands, missing)   -> SQL: case ... end
    pocore_helpers__band_labels(bands, missing)       -> the labels in order, plus the missing label
  missing: the label for values in no band (default 'Not recorded'; an engine band column may name its own,
  e.g. first_gift_band's 'No gift yet').
#}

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
