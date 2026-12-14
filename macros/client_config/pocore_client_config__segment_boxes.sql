{#
  "Start from" in the report (v0.19.0): for each segment that declares boxes, the checkbox values that make
  it up, as the report shows them. A segment is offered only when every one of its box dimensions is a
  report dimension (module__insights.dimensions); otherwise it is left out. Values are checked: a
  lifecycle stage id or band label that doesn't exist stops the build.

    pocore_client_config__segment_boxes() -> [{'segment_id', 'boxes': [{'dimension', 'values': [labels]}]}]

  pocore_segment_boxes_match (tests/) checks each segment's people now = the report's count for its boxes.

  A segment declares boxes in its config as {dimension: [values]}, e.g.
      boxes: {lifecycle_stage: [lapsed], lifetime_giving_band: ["$100 - $249", "$250 - $999"]}
  lifecycle_stage values are stage ids, turned into the stage labels the report shows; any other
  dimension's values are its labels as written (checked only when the engine knows the dimension's
  values, i.e. band columns).
#}
{% macro pocore_client_config__segment_boxes() %}
    {#- report dimensions by name, and lifecycle stage id -> label -#}
    {%- set dims = {} -%}
    {%- for d in pocore_client_config__insights_settings().dimensions -%}{%- do dims.update({d.name: d}) -%}{%- endfor -%}
    {%- set stages = {} -%}
    {%- for st in pocore_engine_config__lifecycle_stages() -%}{%- do stages.update({st.id: st.label}) -%}{%- endfor -%}
    {%- set out = [] -%}
    {%- for g in pocore_client_config__all_segments() if g.boxes -%}
        {%- set boxes = [] -%}
        {#- fits collects a `false` for each box dimension that is not a report dimension
            (a list, because a Jinja loop can't reassign an outer variable) -#}
        {%- set fits = [] -%}
        {%- for dim, values in g.boxes.items() -%}
            {%- if values is string or values | length == 0 -%}
                {{ exceptions.raise_compiler_error("po_core: segment " ~ g.id ~ " boxes." ~ dim ~ " must be a non-empty list") }}
            {%- endif -%}
            {%- if dim in dims -%}
                {%- set labels = [] -%}
                {%- set known = dims[dim].bands | map(attribute='label') | list -%}
                {%- for v in values -%}
                    {%- set label = stages.get(v) if dim == 'lifecycle_stage' else v -%}
                    {%- if label is none or (known and label not in known) -%}
                        {{ exceptions.raise_compiler_error("po_core: segment " ~ g.id ~ " boxes." ~ dim ~ ": '" ~ v ~ "' is not one of its values" ~ ((": " ~ (stages.keys() | join(', ') if dim == 'lifecycle_stage' else known | join(', '))) if known else "")) }}
                    {%- endif -%}
                    {%- do labels.append(label) -%}
                {%- endfor -%}
                {%- do boxes.append({'dimension': dim, 'values': labels}) -%}
            {%- else -%}
                {%- do fits.append(false) -%}
            {%- endif -%}
        {%- endfor -%}
        {%- if fits | length == 0 -%}
            {%- do out.append({'segment_id': g.id, 'boxes': boxes}) -%}
        {%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
