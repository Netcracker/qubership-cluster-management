# Input: `atmos describe stacks --format json`. Output, one tab-separated line per terraform component of every stack:
# stack, component instance, metadata.component (empty when the component has none). Used by `task test:stacks`.
to_entries[] | .key as $stack
| (.value.components.terraform // {}) | to_entries[]
| [$stack, .key, (.value.metadata.component // "")] | @tsv
