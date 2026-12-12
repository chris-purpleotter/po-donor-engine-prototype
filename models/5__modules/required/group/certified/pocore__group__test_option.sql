{{ config(materialized='view') }}
{#
  pocore__group__test_option: the old public name of pocore_foundation__group__test_option, kept as a view until the report reads saved queries
  (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__group__test_option instead.
#}
select * from {{ ref('pocore_foundation__group__test_option') }}
