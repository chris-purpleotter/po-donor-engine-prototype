{#
  Client-chosen extra gift columns (SPEC §6.5), passed through from the same conform
  model as pocore_input__gifts and renamed attr_<name> (e.g. campaign_code, payment_method).

  Not contracted: the column list is the client's choice (var `gifts_extra_columns`, a plain list of
  column names, unlike people_extra_columns' `- name:` entries). Values pass through as-is.
  They flow through pocore_event__gift to pocore_foundation__gift, and can be used in a custom
  rollup's `where` (var `rollups`). Turning them into person-level features ("gave to the spring
  appeal") is otherwise a later step.
#}
{%- set extra = var("gifts_extra_columns") -%}

select
    cast(gift_id as {{ dbt.type_string() }}) as gift_id
    {%- for c in extra %}, {{ c }} as attr_{{ c }} {%- endfor %}
from {{ pocore_client_config__input_model("gifts") }}
