{#
  Is an OPTIONAL module on? A module's models call this in their config:
    {{ config(enabled=pocore_client_config__module_enabled('insights')) }}
  Client switch (their dbt_project.yml), keeping the rest of the module's settings in place:
    vars: {po_core: {module__insights: {enabled: false}}}
  Optional modules (insights, experiment) default to on. segment and cohort have no switch (always built).

  Rule for engine authors: nothing outside a module may ref() a model inside it, or dbt
  fails at parse time when the module is off.

  experiment is also off when var experiment_assignments_model is null. That var lives under the engine's
  vars namespace, so from a client project's config() block this macro can't see it and reports
  experiment as off: client tests on the experiment module shouldn't use this switch.

  (Self-contained on purpose: when a client project calls this as
  po_core.pocore_client_config__module_enabled(...) in a config() block, other engine macros
  aren't in scope. Settings are validated by pocore_client_config__module.)
#}

{% macro pocore_client_config__module_enabled(module) %}
    {%- if module in ['movement', 'cohort'] -%}
        {{ exceptions.raise_compiler_error("po_core: the " ~ module ~ " module has no switch since step 4 of DESIGN_foundation_semantic.md (its tables are foundation tables, always built). Remove the config(enabled=pocore_client_config__module_enabled('" ~ module ~ "')).") }}
    {%- endif -%}
    {%- if module not in ['insights', 'experiment'] -%}
        {{ exceptions.raise_compiler_error("po_core: pocore_client_config__module_enabled called with '" ~ module ~ "'; optional modules: insights, experiment") }}
    {%- endif -%}
    {#- experiment also needs its input: no assignments, nothing to read out -#}
    {%- if module == 'experiment' and var('experiment_assignments_model', none) is none -%}
        {{ return(false) }}
    {%- endif -%}
    {%- set v = (var('module__' ~ module, {}) or {}).get('enabled', true) -%}
    {#- tolerate "false"/"true" strings (e.g. from env vars) as well as real booleans -#}
    {{ return(v if (v is sameas true or v is sameas false) else (v | string | lower == 'true')) }}
{% endmacro %}
