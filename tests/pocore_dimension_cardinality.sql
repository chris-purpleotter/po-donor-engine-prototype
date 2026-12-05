{{ config(enabled=pocore_client_config__module_enabled('insights'), severity='warn') }}

-- Report dimensions should have 8 values or fewer (v0.19.0). Warns, doesn't fail: band the column
-- (bands on its people_extra_columns entry, or acquisition_channel_bands) and list the _band column
-- instead, or drop it from module__insights.dimensions.
-- One row per dimension over the limit, with how many distinct values the cube's 'now' rows have
-- (the people in the population today; 'unknown' counts as a value).

{%- set dims = pocore_client_config__insights_settings().dimensions %}

with cube_now as (select * from {{ ref('pocore_export__insights_cube') }} where period = 'now'),

counts as (
    {%- for d in dims %}
    select '{{ d.name }}' as dimension, count(distinct {{ d.name }}) as value_count from cube_now
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
)

select dimension, value_count from counts where value_count > 8
