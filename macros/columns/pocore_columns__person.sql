{#
  The columns of pocore__person: who each person is.

  The contract's person columns, the same for every client. The client's own columns are never copied
  into the engine (step 4): segment rules and the cube join them from the client's people model
  (pocore_client_config__client_columns).

  Edit this only when the ENGINE gains a new contract column for every client.
  Used by: pocore_entity__person, the segment module (segment rules can use these), the insights cube.
#}
{% macro pocore_columns__person() %}
    {{ return(['created_at', 'person_type', 'is_deceased', 'region', 'acquisition_channel', 'acquisition_theme', 'acquisition_cost']) }}
{% endmacro %}
