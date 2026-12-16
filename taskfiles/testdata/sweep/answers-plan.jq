# The cloud account of `task test:sweep:plan` (--arg cloud azure|gcp), as the answers of curl.sh: the expired run "old",
# complete, so that the plan decides to delete it. A case puts its own answers in front of these.
def old: {"managed-by": "qubership-cluster-management", tenant: "t", stage: "s", environment: "env-old",
  "qcm-run-id": "old", "qcm-owner": "me", "qcm-flow": "dev", "qcm-expires-at": "1700000000"};
def answer($pattern; $answer): "\($pattern)|\($answer | if type == "string" then . else tojson end)";
def empty_scope: {"zones/z-a": {warning: {code: "NO_RESULTS_ON_PAGE"}}};

if $cloud == "azure" then
  ("/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/env-old") as $g
  | answer("*/resourcegroups?*"; {value: [{id: $g, name: "env-old", location: "westeurope", tags: old, properties: {provisioningState: "Succeeded"}}]}),
    answer("*/resources?*"; {value: [{id: "\($g)/providers/Microsoft.Network/virtualNetworks/vnet", type: "Microsoft.Network/virtualNetworks", tags: old, createdTime: "2023-11-14T12:00:00.1234567Z"}]}),
    answer("*/locks?*"; {value: []})
else
  def link($kind; $name; $labels): {selfLink: "https://compute.test/v1/projects/p/\($kind)/\($name)", labels: $labels, creationTimestamp: "2023-11-14T04:00:00.000-08:00"};
  answer("*aggregated/instances*"; {items: {"zones/us-central1-a": {instances: [link("zones/us-central1-a/instances"; "vm-old"; old)]}, "zones/us-central1-b": {warning: {code: "NO_RESULTS_ON_PAGE"}}}}),
  answer("*aggregated/disks*"; {items: empty_scope}),
  answer("*aggregated/addresses*"; {items: empty_scope}),
  answer("*aggregated/forwardingRules*"; {items: empty_scope}),
  answer("*/clusters*"; {clusters: [{selfLink: "https://container.test/v1/projects/p/locations/us-central1/clusters/c-old", location: "us-central1",
    resourceLabels: old, createTime: "2023-11-14T12:00:00+00:00", status: "RUNNING"}]})
end
