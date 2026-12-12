{{ config(enabled=pocore_client_config__module_enabled('movement'), materialized='table') }}
{#
  pocore__person__year: the old public name of pocore_foundation__person__fiscal_year, kept as a copy until the report reads saved queries
  (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__person__fiscal_year instead.
#}
select * from {{ ref('pocore_foundation__person__fiscal_year') }}
