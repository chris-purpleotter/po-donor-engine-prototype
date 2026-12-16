{#
  band_case: SQL case putting expr into labelled bands. A band is {label, min, max}: min inclusive,
  max exclusive, either optional. Nulls and values in no band get the missing label.
  band_labels: the labels in order, then the missing label.
#}

{% macro pocore_helpers__band_case(expr, bands, missing='Not recorded') -%}
    case
        {%- for b in bands %}
        when {% if b.get('min') is not none %}{{ expr }} >= {{ b.min }}{% endif %}{% if b.get('min') is not none and b.get('max') is not none %} and {% endif %}{% if b.get('max') is not none %}{{ expr }} < {{ b.max }}{% endif %}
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
