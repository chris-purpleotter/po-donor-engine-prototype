{#
  The columns of pocore_foundation__person: who each person is.

  Built from config, so you never edit this for a client:
    - the contract's person columns (fixed)
    - acquisition_channel_band (v0.19.0: the client's acquisition_channel_bands, else a copy)
    - plus one attr_<name> column per entry in the client's `people_extra_columns` var, and
      attr_<name>_band for entries with bands (both from pocore_client_config__people_attr_columns())

  Edit this only when the ENGINE gains a new contract column for every client.
  Used by: pocore_entity__person, the group module (group rules can use these), the insights cube.
#}
{% macro pocore_columns__person() %}
    {%- set columns = ['created_at', 'person_type', 'is_deceased', 'region', 'acquisition_channel', 'acquisition_channel_band', 'acquisition_theme'] -%}
    {%- for name in pocore_client_config__people_attr_columns() -%}
        {%- do columns.append(name) -%}
    {%- endfor -%}
    {{ return(columns) }}
{% endmacro %}
