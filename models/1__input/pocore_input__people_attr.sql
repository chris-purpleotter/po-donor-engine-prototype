{#
  Client-chosen extra donor columns (SPEC §6.5), passed through from the same conform
  model as pocore_input__people and renamed attr_<name>.

  Not contracted: the column list is the client's choice (var `people_extra_columns`, read through
  pocore_client_config__people_extra_columns). Bands (attr_<name>_band) are added in pocore_entity__person.
  Values pass through as-is (no casting). They flow through pocore_entity__person into
  pocore_rollup__person__month_end_lookback and pocore_foundation__person, so they can be used in
  group rules and the report's dimensions.

  D7 applies: current values only, so only attributes that DON'T change because of giving
  (board member, volunteer, wealth rating, ...). Never donor status / major-donor flags.
#}
{%- set extra = pocore_client_config__people_extra_columns() -%}  {#- [{name, bands}], checked -#}

select
    cast(person_id as {{ dbt.type_string() }}) as person_id
    {%- for c in extra %}, {{ c.name }} as attr_{{ c.name }} {%- endfor %}
from {{ pocore_client_config__input_model("people") }}
