-- 05 Segments: true / false columns at person x month-end (standard_segments, client_segments), SPEC §5a and §6.7.
-- A segment is just a filter on the month-end table; MetricFlow's segment_<id> saved queries filter on the same column.

-- query: who is in each standard segment at 2026-09-30 (D08 is an organisation and D09 is deceased: outside the population)
select person_month_end.person_id, person_month_end.lifecycle_stage, standard_segments.is_segment_population,
       standard_segments.is_std_lapsed_v1, standard_segments.is_std_deep_lapsed_v1, standard_segments.is_std_prospect_v1
from main.foundation__person__month_end as person_month_end
join main.standard_segments as standard_segments
  on standard_segments.person_id = person_month_end.person_id
 and standard_segments.month_end_date = person_month_end.month_end_date
where person_month_end.month_end_date = '2026-09-30'
order by 1

-- query: a segment's history: std_lapsed_v1 people per month-end and how many gave within 180 days (finished windows only)
select person_month_end.month_end_date,
       count(*)                                                                       as people,
       sum(case when person_month_end.is_complete_180d then person_month_end.gave_180d end) as gave_180d,
       bool_and(person_month_end.is_complete_180d)                                    as is_finished
from main.foundation__person__month_end as person_month_end
join main.standard_segments as standard_segments
  on standard_segments.person_id = person_month_end.person_id
 and standard_segments.month_end_date = person_month_end.month_end_date
where standard_segments.is_std_lapsed_v1
group by 1
order by 1 desc
limit 15

-- query: entering a stage: who became lapsed at each month-end (months_since_stage_entered = 0), and from where
select month_end_date, person_id, previous_lifecycle_stage, lifecycle_stage
from main.foundation__person__month_end
where lifecycle_stage = 'lapsed' and months_since_stage_entered = 0
order by 1
