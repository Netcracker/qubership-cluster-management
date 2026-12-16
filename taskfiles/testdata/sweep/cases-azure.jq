# Cases of the Azure part of taskfiles/sweep.jq: exits 1 with one line per failed case, prints nothing when all pass
# (task test:sweep). The rules that all clouds share are in cases.jq.
include "sweep";

def now: 1797329400;
def sub: "11111111-1111-1111-1111-111111111111";
def opts: {now: now, account: sub, scope: "dedicated", allowed_accounts: [sub], max_runs: 3, max_resources: 5, cloud: "azure"};
def tags($run; $expires): {"managed-by": managed_by, tenant: "t", stage: "s", environment: "env-\($run)",
  "qcm-run-id": $run, "qcm-owner": "nightly", "qcm-flow": "nightly", "qcm-expires-at": ($expires | tostring)};
def run($run): tags($run; now - 7200);
def gid($g): "/subscriptions/\(sub)/resourceGroups/\($g)";
def group($g; $tags): {id: gid($g), name: $g, location: "westeurope", tags: $tags, properties: {provisioningState: "Succeeded"}};
def res($g; $type; $name; $tags; $created):
  {id: "\(gid($g))/providers/\($type)/\($name)", type: $type, tags: $tags} + (if $created == null then {} else {createdTime: ($created | todate)} end);
def vnet($run): res("g-\($run)"; "Microsoft.Network/virtualNetworks"; "vnet"; run($run); now - 10800);
# A run that expired two hours ago: a group with a network created three hours ago.
def base($run): {groups: [group("g-\($run)"; run($run))], resources: [vnet($run)], locks: []};
def alien($tags): res("g-a"; "Microsoft.Compute/disks"; "d"; $tags; now - 10800);
def lock($scope): {id: "\($scope)/providers/Microsoft.Authorization/locks/l"};
def cluster($g; $tags): res($g; "Microsoft.ContainerService/managedClusters"; "aks"; $tags; now - 10800);
def node_group($g; $tags; $of): group($g; $tags) + {managedBy: "\(gid($of))/providers/Microsoft.ContainerService/managedClusters/aks"};

# The run "a" with a cluster and the group of its nodes, which holds $more.
def with_nodes($tags; $more): base("a") | .resources += [cluster("g-a"; run("a"))] + $more | .groups += [node_group("MC_g-a"; $tags; "g-a")];
def with_nodes($more): with_nodes(run("a"); $more);
def in_nodes($type; $tags): res("MC_g-a"; $type; "n"; $tags; now - 10800);
def in_group($type; $tags): res("g-a"; $type; "n"; $tags; now - 10800);
def live: run("a") + {"qcm-expires-at": "\(now + 7200)"};

def scan($table; $in): azure_items($table; [{value: $in.groups}]; [{value: $in.resources}]; [{value: $in.locks}]);

# name, input, expected {run id: decision}, text that a reason must contain, and the groups that the runs delete.
def cases:
  {name: "an expired run is due", in: base("a"), want: {a: "delete"}, delete: ["g-a"]},
  {name: "a run before its expiry", in: (base("a") | .groups[0].tags["qcm-expires-at"] = "\(now + 60)" | .resources[0].tags["qcm-expires-at"] = "\(now + 60)"), want: {a: "live"}},
  {name: "a resource without tags in the group", in: (base("a") | .resources += [alien({})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource of another run in the group", in: (base("a") | .resources += [alien(run("b"))]), want: {a: "report", b: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource of a live run in the group", in: (base("a") | .resources += [alien(run("b") + {"qcm-expires-at": "\(now + 60)"})]), want: {a: "report", b: "live"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource of an expired run in the group of a live one", in: (base("a") | .groups[0].tags = live | .resources[0].tags = live | .groups += [group("g-b"; run("b"))] | .resources += [vnet("b"), alien(run("b"))]),
    want: {a: "live", b: "delete"}, delete: ["g-b"], stays: "/disks/d"},
  {name: "a resource of the run with a later expiry", in: (base("a") | .resources += [alien(live)]), want: {a: "report"}, reason: "differ in expiry"},
  {name: "a resource of the run with only its id", in: (base("a") | .resources += [alien({"qcm-run-id": "a"})]), want: {a: "report"}, reason: "has this run id and malformed tags"},
  {name: "a resource of the run with the tags of another stack", in: (base("a") | .resources += [alien(run("a") + {environment: "prod"})]), want: {a: "report"}, reason: "belong to several stacks"},
  {name: "a resource of a type that is not in the table", in: (base("a") | .resources += [in_group("Microsoft.Storage/storageAccounts"; run("a"))]), want: {a: "report"}, reason: "is of a type that is not in taskfiles/sweep-azure.json"},
  {name: "a child resource of another run", in: (base("a") | .resources += [in_group("Microsoft.Sql/servers/databases"; run("b"))]), want: {a: "report", b: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a child resource of the run", in: (base("a") | .resources += [in_group("Microsoft.Sql/servers/databases"; run("a"))]), want: {a: "delete"}},
  {name: "a child resource with only the id of another run", in: (base("a") | .resources += [in_group("Microsoft.Sql/servers/databases"; {"qcm-run-id": "b"})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a child resource of a stack without managed-by", in: (base("a") | .resources += [in_group("Microsoft.Sql/servers/databases"; {tenant: "t", stage: "prod", environment: "prod"})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a child resource with the tags of a stack only", in: (base("a") | .resources += [in_group("Microsoft.Sql/servers/databases"; {"managed-by": managed_by})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource with the tags of the stack in a group without a run", in: (base("a") | .groups += [group("g-x"; {})] | .resources += [res("g-x"; "Microsoft.Compute/disks"; "d"; run("a") | with_entries(select(.key | startswith("qcm-") | not)); now - 10800)]),
    want: {a: "report"}, reason: "of the same stack has no valid run tags"},
  {name: "a resource of the run outside every group", in: (base("a") | .resources += [alien(run("a")) | .id = "/subscriptions/\(sub)/providers/Microsoft.Compute/disks/d"]), want: {a: "delete"}, delete: ["g-a"], stays: "/disks/d"},
  {name: "a resource of the run is not foreign", in: (base("a") | .resources += [alien(run("a"))]), want: {a: "delete"}},
  {name: "ids in other letters", in: (base("a") | .resources[0].id |= ascii_upcase), want: {a: "delete"}},
  {name: "a child resource has no tags of its own", in: (base("a") | .resources += [res("g-a"; "Microsoft.Compute/virtualMachines/extensions"; "x"; {}; null)]), want: {a: "delete"}},
  {name: "a lock on the group", in: (base("a") | .locks += [lock(gid("g-a"))]), want: {a: "report"}, reason: "has a lock"},
  {name: "a lock on a resource in the group", in: (base("a") | .locks += [lock("\(gid("g-a"))/providers/Microsoft.Compute/virtualMachines/vm")]), want: {a: "report"}, reason: "has a lock"},
  {name: "a lock on the subscription", in: (base("a") | .locks += [lock("/subscriptions/\(sub)")]), want: {a: "report"}, reason: "has a lock"},
  {name: "a lock on another group", in: (base("a") | .locks += [lock(gid("g-x"))]), want: {a: "delete"}},
  {name: "a recovery services vault in the group", in: (base("a") | .resources += [res("g-a"; "Microsoft.RecoveryServices/vaults"; "v"; run("a"); now - 10800)]), want: {a: "report"}, reason: "holds a resource that is never deleted"},
  {name: "a registry in the group", in: (base("a") | .resources += [res("g-a"; "Microsoft.ContainerRegistry/registries"; "r"; run("a"); now - 10800)]), want: {a: "report"}, reason: "holds a resource that is never deleted"},
  {name: "a resource of the run in a group without a run", in: (base("a") | .groups += [group("g-x"; {})] | .resources += [res("g-x"; "Microsoft.Compute/disks"; "d"; run("a"); now - 10800)]), want: {a: "delete"}, delete: ["g-a"], stays: "/disks/d"},
  {name: "the node group of a cluster of the run goes with it",
    in: (base("a") | .resources += [cluster("g-a"; run("a"))] | .groups += [node_group("MC_g-a"; run("a"); "g-a")]), want: {a: "delete"}, delete: ["g-a"]},
  {name: "what AKS puts into the node group", in: with_nodes([in_nodes("Microsoft.Compute/virtualMachineScaleSets"; {}), in_nodes("Microsoft.Network/loadBalancers"; run("a")), in_nodes("Microsoft.Network/routeTables"; run("a"))]), want: {a: "delete"}, delete: ["g-a"]},
  {name: "a lock on the node group", in: (with_nodes([]) | .locks += [lock(gid("MC_g-a"))]), want: {a: "report"}, reason: "has a lock"},
  {name: "a resource of a live run in the node group", in: with_nodes([in_nodes("Microsoft.Compute/disks"; run("b") + {"qcm-expires-at": "\(now + 60)"})]), want: {a: "report", b: "live"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource of a customer stack in the node group", in: with_nodes([in_nodes("Microsoft.Compute/disks"; {"managed-by": managed_by, tenant: "t", stage: "prod", environment: "prod"})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a resource of the run with a later expiry in the node group", in: with_nodes([in_nodes("Microsoft.Compute/disks"; live)]), want: {a: "report"}, reason: "differ in expiry"},
  {name: "a node group without tags", in: with_nodes({}; []), want: {a: "report"}, reason: "has a node group without the tags of this run"},
  {name: "a node group of another run", in: with_nodes(run("b") + {"qcm-expires-at": "\(now + 60)"}; []), want: {a: "report", b: "live"}, reason: "has a node group without the tags of this run"},
  {name: "a node group without tags that holds a disk of a live run", in: with_nodes({}; [in_nodes("Microsoft.Compute/disks"; run("b") + {"qcm-expires-at": "\(now + 60)"})]), want: {a: "report", b: "live"}, reason: "holds a resource of no run or of another run"},
  {name: "a node group without tags that holds a disk of a customer stack", in: with_nodes({}; [in_nodes("Microsoft.Compute/disks"; {"managed-by": managed_by, stage: "prod"})]), want: {a: "report"}, reason: "holds a resource of no run or of another run"},
  {name: "a node group without tags that holds a registry", in: with_nodes({}; [in_nodes("Microsoft.ContainerRegistry/registries"; {})]), want: {a: "report"}, reason: "holds a resource that is never deleted"},
  {name: "a node group without tags and with a lock", in: (with_nodes({}; []) | .locks += [lock(gid("MC_g-a"))]), want: {a: "report"}, reason: "has a lock"},
  {name: "a cluster in the node group", in: with_nodes([in_nodes("Microsoft.ContainerService/managedClusters"; run("a"))]), want: {a: "report"}, reason: "has a cluster in the group of its nodes"},
  {name: "a registry in the node group", in: with_nodes([in_nodes("Microsoft.ContainerRegistry/registries"; run("a"))]), want: {a: "report"}, reason: "holds a resource that is never deleted"},
  {name: "the node group of a cluster of another run",
    in: (base("a") + {groups: [group("g-a"; run("a")), group("g-b"; run("b")), node_group("MC_x"; run("a"); "g-b")],
      resources: [vnet("a"), vnet("b"), cluster("g-b"; run("b"))]}), want: {a: "report", b: "report"}, reason: "is managed by something that is not a cluster of this run"},
  {name: "the node group of a cluster that is not there", in: (base("a") | .groups += [node_group("MC_x"; run("a"); "g-b")]), want: {a: "report"}, reason: "is managed by"},
  {name: "no creation time in the group", in: (base("a") | .resources[0] |= del(.createdTime)), want: {a: "report"}, reason: "creation time"},
  {name: "the earliest creation time counts", in: (base("a") | .resources += [res("g-a"; "Microsoft.Network/publicIPAddresses"; "ip"; run("a"); now - 100)]), want: {a: "delete"}},
  {name: "a group being deleted", in: (base("a") | .groups[0].properties.provisioningState = "Deleting"), want: {}},
  {name: "a resource of another run in a group being deleted", in: (base("a") | .groups[0].properties.provisioningState = "Deleting" | .resources += [alien(run("b"))]), want: {}},
  {name: "a group without run tags", in: {groups: [group("g-x"; {})], resources: [], locks: []}, want: {}},
  {name: "a group of a customer stack", in: {groups: [group("g-x"; {"managed-by": managed_by, tenant: "t", stage: "prod", environment: "prod"})], resources: [], locks: []}, want: {}};

def failed_decisions($table):
  cases as $c
  | ([scan($table; $c.in) | sweep_plan($table; opts; [])] | if length == 1 then .[0] else error("\($c.name): \(length) plans") end) as $p
  | ($p.runs | map({(.run_id): .decision}) | add // {}) as $got
  | (select($got != $c.want) | "\($c.name): \($got), expected \($c.want)"),
    (select($c.reason != null and ([$p.runs[].reasons[]] | any(contains($c.reason)) | not)) | "\($c.name): no reason with \($c.reason): \([$p.runs[].reasons[]])"),
    (select($c.delete != null and [$p.runs[].delete[].id] != ($c.delete | map(gid(.)))) | "\($c.name): deletes \([$p.runs[].delete[].id]), expected \($c.delete)"),
    (select($c.stays != null and ([$p.runs[].report[].id] | any(endswith($c.stays)) | not)) | "\($c.name): \($c.stays) is not reported"),
    (select(any($p.runs[]; .decision == "delete" and .reasons != [])) | "\($c.name): delete in spite of a reason");

def check($name; ok): if [ok] == [true] then empty else "\($name): failed" end;

def failed_details($table):
  scan($table; base("a")) as $items
  | check("the group is an item"; $items[0] | .type == "azurerm_resource_group" and .id == gid("g-a") and .region == "westeurope" and .created == null and .stops == []),
    check("each resource is an item, with its time"; $items[1] | .type == "azurerm_virtual_network" and .id == vnet("a").id and .tags == run("a") and .created == now - 10800 and .stops == []),
    check("a resource elsewhere has its time"; scan($table; {groups: [], resources: [vnet("a")], locks: []}) | length == 1 and .[0].type == "azure_resource_elsewhere" and .[0].created == now - 10800),
    check("partial run tags in a group without a run are a leftover"; scan($table; {groups: [group("g-a"; {})], resources: [alien({"qcm-owner": "me"})], locks: []}) | sweep_plan($table; opts; []).leftovers | length == 1),
    check("a group with an unexpected id stops the scan"; [try scan($table; {groups: [group("g"; {}) | .id = "/x"], resources: [], locks: []}) catch .] | length == 1 and (.[0] | type) == "string"),
    check("only five stops are kept"; scan($table; base("a") | .resources += [range(7) as $i | alien({}) | .id += "\($i)"])[0].stops | length == 5),
    check("a repeated entry counts once"; scan($table; base("a") | .groups += .groups | .resources += (.resources | map(.id |= ascii_upcase))) | length == 2),
    (("resources", "groups") as $list | check("an entry of the \($list) that changed stops the scan";
      [try scan($table; base("a") | .[$list] += (.[$list] | map(.tags = {} | .id |= ascii_upcase))) catch .] | length == 1 and (.[0] | type == "string" and contains("changed while the lists were read")))),
    check("a group that is being deleted is pending"; scan($table; base("a") | .groups[0].properties.provisioningState = "Deleting")[0].state == "pending"),
    check("the node group is covered, with what AKS puts into it"; [scan($table; with_nodes([in_nodes("Microsoft.Compute/virtualMachineScaleSets"; {})]))[] | select(.id | contains("MC_g-a"))]
      | length == 2 and all(.type == "azure_node_resource_group" and .stops == [])),
    check("a type that is not in the table names this table"; [[{type: "unknown", id: "x", region: "r", tags: run("a"), created: (now - 10800), state: "alive", used_by: []}] | sweep_plan($table; opts; []).runs[].reasons[]]
      | any(contains("taskfiles/sweep-azure.json"))),
    check("the node group is in the table"; [$table[] | select(.type == "azure_node_resource_group" and .action == "covered")] | length == 1);

def failed_options:
  def bad($name; f; $want): ([try f catch .]) as $got | check("options: \($name)"; $got | length == 1 and (.[0] | type) == "string" and (.[0] | contains($want)));
  check("options of a subscription"; options("azure"; "dedicated"; sub; "2"; "60"; sub; now) == {now: now, account: sub, scope: "dedicated", allowed_accounts: [sub], max_runs: 2, max_resources: 60, cloud: "azure"}),
  bad("an AWS account"; options("azure"; "dedicated"; "111122223333"; "2"; "60"; sub; now); "ALLOWED_ACCOUNTS must list subscription ids"),
  bad("a GUID in capitals"; options("azure"; "dedicated"; "AAAAAAAA-1111-1111-1111-111111111111"; "2"; "60"; sub; now); "ALLOWED_ACCOUNTS"),
  bad("a line break after a subscription"; options("azure"; "dedicated"; "\(sub)\n"; "2"; "60"; sub; now); "ALLOWED_ACCOUNTS"),
  check("an AWS account is still 12 digits"; options("dedicated"; "111122223333"; "2"; "60"; "111122223333"; now).allowed_accounts == ["111122223333"]);

def failed_pages:
  check("a list"; [{value: []} | azure_page_problem] == []),
  check("no list"; [{} | azure_page_problem] == ["the answer has no list"]),
  check("a list that is not a list"; [{value: {}} | azure_page_problem] == ["the answer has no list"]),
  check("the next page"; [{value: [], nextLink: "https://x/y?z=1"} | next_link] == ["https://x/y?z=1"]),
  check("no next page"; [{value: []}, {value: [], nextLink: null}, {value: [], nextLink: ""} | next_link] == []);

[failed_decisions($table[0]), failed_details($table[0]), failed_options, failed_pages]
| if . == [] then empty else "\(join("\n"))\n" | halt_error(1) end
