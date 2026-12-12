{{ config(enabled=pocore_client_config__module_enabled('experiment'), materialized='table') }}
{#
  pocore__experiment: the old public name of pocore_foundation__experiment, kept as a copy until the report reads saved queries
  (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__experiment instead.
#}
select * from {{ ref('pocore_foundation__experiment') }}
