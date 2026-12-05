{#
  Return the CLIENT model that provides one of the engine's inputs: 'people', 'gifts', and the
  optional 'spend' and 'experiment_assignments'. Each input has a var <input>_model naming the
  client model (defaults in dbt_project.yml: people_model 'people', gifts_model 'gifts'; the
  optional ones default to null, which switches their input models off).

      {{ pocore_client_config__input_model('gifts') }}
        -> var('gifts_model')               e.g. 'conform_gifts' (engine default: 'gifts')
        -> ref(project_name, 'conform_gifts')

  project_name = the ROOT project being run, i.e. always the client project.
  Naming the project explicitly (two-argument ref) makes the dependency on the
  client's model intentional and stops dbt's "package node depends on root
  project node" warning.

  Future (non-breaking, MINOR): an optional `<input>_package` var defaulting to
  project_name, if conform ever ships as a shared package (e.g. NPSP).
#}

{% macro pocore_client_config__input_model(input) %}
    {{ return(ref(project_name, var(input ~ '_model'))) }}
{% endmacro %}
