{#
  ref() to the client model behind an engine input ('people', 'gifts', 'spend', 'touches',
  'experiment_assignments'), named by var <input>_model.
  The two-argument ref (root project) avoids dbt's "package node depends on root project node" warning.
#}

{% macro pocore_client_config__input_model(input) %}
    {{ return(ref(project_name, var(input ~ '_model'))) }}
{% endmacro %}
