{#
  Is an optional module (insights, experiment) on? Models use it in config(enabled=...).
  Nothing outside a module may ref() a model inside it, or dbt fails at parse when the module is off.
  Self-contained: called from a client's config() block, other engine macros aren't in scope.
  From a client project it can't see the engine's experiment_assignments_model var, so experiment reads as off.
#}

{% macro pocore_client_config__module_enabled(module) %}
    {%- if module not in ['insights', 'experiment'] -%}
        {{ exceptions.raise_compiler_error("po_core: pocore_client_config__module_enabled called with '" ~ module ~ "'; optional modules: insights, experiment") }}
    {%- endif -%}
    {%- if module == 'experiment' and var('experiment_assignments_model', none) is none -%}
        {{ return(false) }}
    {%- endif -%}
    {%- set v = (var('module__' ~ module, {}) or {}).get('enabled', true) -%}
    {#- accept "true"/"false" strings, e.g. from env vars -#}
    {{ return(v if (v is sameas true or v is sameas false) else (v | string | lower == 'true')) }}
{% endmacro %}
