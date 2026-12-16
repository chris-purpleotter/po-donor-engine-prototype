{#
  Clamp expr to [low, high]; null stays null.
  Not least()/greatest(): their null handling differs by warehouse, and SQL Server only has them from 2022.
#}

{% macro pocore_helpers__clamp(expr, low, high) %}
    case
        when {{ expr }} < {{ low }} then {{ low }}
        when {{ expr }} > {{ high }} then {{ high }}
        else {{ expr }}
    end
{%- endmacro %}
