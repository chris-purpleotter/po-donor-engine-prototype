-- Hand-calculated segment membership for every fixture donor at as_of = 2026-09-30, from the segment columns
-- (is_std_* on foundation__snapshot__person_month_end, client_segments).
-- Fails on any missing OR unexpected row (zero rows = pass).
--
-- Stages (see assert_lifecycle_stages_2026_09_30): D01 lapsed, D02 deep_lapsed, D03 active,
-- D04 lapsed, D05 sustainer, D06 lapsed, D07 prospect, D08 prospect, D09 deep_lapsed, D10 lapsed.
-- Default filter: D09 is deceased -> in NO segment. D08 is an organization: in the population (stage prospect: only
-- a grant, not eligible) but in NO standard segment (individuals only); the fixture's own could-go-monthly rule
-- doesn't filter person_type, so D08 is in it: a client segment may include organisations.
-- cust_lapsed_100 (lapsed and lifetime >= $100):
--   D01 $125 yes; D04 $40 no; D06 $0 (refunded) no; D10 $250 (capital gift excluded) yes.
-- cust_board (is_board_member, a column of the client's people model): D10 only.
-- cust_givers (gift_count_lifetime > 0): D01-D06, D10 (D06's gift was refunded but still counts
--   as a gift made; D07 has none).
-- cust_givers_web (has given and acquisition_channel = 'Web'): D01, D04, D06.
-- cust_individuals: every individual who isn't deceased (D01-D07, D10).
-- cust_lapsed_individuals (individuals, stage lapsed): the same people as std_lapsed.
-- cust_big_gift (largest_gift_lifetime >= 100): D03 ($100, $150) and D10 ($250);
--   D08's $10,000 is a grant (not eligible).

with expected as (
    select 'std_lapsed' as segment_id, 'D01' as person_id union all
    select 'std_lapsed',      'D04' union all
    select 'std_lapsed',      'D06' union all
    select 'std_lapsed',      'D10' union all
    select 'std_deep_lapsed', 'D02' union all
    select 'std_active',      'D03' union all
    select 'std_sustainer',   'D05' union all
    select 'std_prospect',    'D07' union all
    select 'cust_lapsed_100', 'D01' union all
    select 'cust_lapsed_100', 'D10' union all
    select 'cust_board',      'D10' union all
    select 'cust_big_gift',   'D03' union all
    select 'cust_big_gift',   'D10' union all
    select 'cust_givers',     'D01' union all
    select 'cust_givers',     'D02' union all
    select 'cust_givers',     'D03' union all
    select 'cust_givers',     'D04' union all
    select 'cust_givers',     'D05' union all
    select 'cust_givers',     'D06' union all
    select 'cust_givers',     'D10' union all
    -- cust_could_go_monthly (lifecycle_stage <> 'sustainer'): everyone in the population except D05
    select 'cust_could_go_monthly', 'D01' union all
    select 'cust_could_go_monthly', 'D02' union all
    select 'cust_could_go_monthly', 'D03' union all
    select 'cust_could_go_monthly', 'D04' union all
    select 'cust_could_go_monthly', 'D06' union all
    select 'cust_could_go_monthly', 'D07' union all
    select 'cust_could_go_monthly', 'D08' union all
    select 'cust_could_go_monthly', 'D10' union all
    select 'cust_givers_web', 'D01' union all
    select 'cust_givers_web', 'D04' union all
    select 'cust_givers_web', 'D06' union all
    select 'cust_individuals', 'D01' union all
    select 'cust_individuals', 'D02' union all
    select 'cust_individuals', 'D03' union all
    select 'cust_individuals', 'D04' union all
    select 'cust_individuals', 'D05' union all
    select 'cust_individuals', 'D06' union all
    select 'cust_individuals', 'D07' union all
    select 'cust_individuals', 'D10' union all
    select 'cust_lapsed_individuals', 'D01' union all
    select 'cust_lapsed_individuals', 'D04' union all
    select 'cust_lapsed_individuals', 'D06' union all
    select 'cust_lapsed_individuals', 'D10'
),

-- every segment column, one row per member at 2026-09-30
{%- set standard = ['std_prospect', 'std_new', 'std_active', 'std_lapsed', 'std_deep_lapsed', 'std_sustainer'] %}
{%- set custom = ['cust_lapsed_100', 'cust_board', 'cust_could_go_monthly', 'cust_big_gift', 'cust_givers', 'cust_givers_web', 'cust_individuals', 'cust_lapsed_individuals'] %}
actual as (
    {%- for id in standard %}
    select '{{ id }}' as segment_id, person_id from {{ ref('foundation__snapshot__person_month_end') }}
    where is_{{ id }} and month_end_date = cast('2026-09-30' as date)
    union all
    {%- endfor %}
    {%- for id in custom %}
    select '{{ id }}', person_id from {{ ref('client_segments') }}
    where is_{{ id }} and month_end_date = cast('2026-09-30' as date)
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
)

select 'missing' as problem, e.segment_id, e.person_id
from expected as e
left join actual as a on a.segment_id = e.segment_id and a.person_id = e.person_id
where a.person_id is null

union all

select 'unexpected' as problem, a.segment_id, a.person_id
from actual as a
left join expected as e on e.segment_id = a.segment_id and e.person_id = a.person_id
where e.person_id is null
