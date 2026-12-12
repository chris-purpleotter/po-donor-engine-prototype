{{ config(materialized='view') }}
{#
  pocore__group: the old public name of pocore_foundation__group, kept as a view until the report reads saved queries
  (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__group instead.
#}
select * from {{ ref('pocore_foundation__group') }}
