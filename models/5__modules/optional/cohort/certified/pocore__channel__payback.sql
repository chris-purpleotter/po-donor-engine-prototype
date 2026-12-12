{%- set has_cost = pocore_client_config__has_people_extra('acquisition_cost') or var('spend_model', none) is not none -%}
{{ config(enabled=pocore_client_config__module_enabled('cohort') and has_cost, materialized='table') }}
{#
  pocore__channel__payback: the old public name of pocore_foundation__channel__payback, kept as a copy until the report
  reads saved queries (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__channel__payback instead.
#}
select * from {{ ref('pocore_foundation__channel__payback') }}
