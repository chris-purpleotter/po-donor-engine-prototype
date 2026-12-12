{# a table, not a view: an existing install already has a table by this name, and dbt won't turn a table into a view without --full-refresh #}
{#
  pocore__group: the old public name of pocore_foundation__group, kept as a copy until the report reads saved queries
  (DESIGN_foundation_semantic.md, step 4 deletes it). Read pocore_foundation__group instead.
#}
select * from {{ ref('pocore_foundation__group') }}
