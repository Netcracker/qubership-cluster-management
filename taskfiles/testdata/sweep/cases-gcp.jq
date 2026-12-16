# Cases of the GCP part of taskfiles/sweep.jq: exits 1 with one line per failed case, prints nothing when all pass
# (task test:sweep). The rules that all clouds share are in cases.jq.
include "sweep";

def now: 1797329400;
def project: "qcm-test-project";
def opts: {now: now, account: project, scope: "dedicated", allowed_accounts: [project], max_runs: 3, max_resources: 5, cloud: "gcp"};
def labels($run; $expires): {"managed-by": managed_by, tenant: "t", stage: "s", environment: "env-\($run)",
  "qcm-run-id": $run, "qcm-owner": "nightly", "qcm-flow": "nightly", "qcm-expires-at": ($expires | tostring)};
def run($run): labels($run; now - 7200);
def url($kind; $name): "https://compute.test/v1/projects/\(project)/\($kind)/\($name)";
def created: ((now - 10800) | todate);
def vm($name; $labels): {selfLink: url("zones/us-central1-a/instances"; $name), labels: $labels, creationTimestamp: created, status: "RUNNING"};
def disk($name; $labels): {selfLink: url("zones/us-central1-a/disks"; $name), labels: $labels, creationTimestamp: created, status: "READY"};
def address($name; $labels): {selfLink: url("regions/us-central1/addresses"; $name), labels: $labels, creationTimestamp: created, status: "RESERVED"};
def rule($name; $labels): {selfLink: url("regions/us-central1/forwardingRules"; $name), labels: $labels, creationTimestamp: created};
def cluster($name; $labels): {selfLink: "https://container.test/v1/projects/\(project)/locations/us-central1/clusters/\($name)", location: "us-central1",
  resourceLabels: $labels, createTime: created, status: "RUNNING"};
# A run that expired two hours ago: a VM and a cluster created three hours ago.
def base($run): {instances: [vm("vm-\($run)"; run($run))], disks: [], addresses: [], rules: [], clusters: [cluster("c-\($run)"; run($run))]};

def scan($table; $in):
  def page($scope; $key; $list): [{items: {($scope): {($key): $list}, "zones/us-central1-b": {warning: {code: "NO_RESULTS_ON_PAGE"}}}}];
  gcp_items($table; page("zones/us-central1-a"; "instances"; $in.instances); page("zones/us-central1-a"; "disks"; $in.disks);
    page("regions/us-central1"; "addresses"; $in.addresses); page("regions/us-central1"; "forwardingRules"; $in.rules); [{clusters: $in.clusters}]);

# name, input, expected {run id: decision}, text that a reason must contain, and the names that the runs delete in order.
def cases:
  {name: "an expired run is due", in: base("a"), want: {a: "delete"}, delete: ["c-a", "vm-a"]},
  {name: "a run before its expiry", in: (base("a") | .clusters[0].resourceLabels["qcm-expires-at"] = "\(now + 60)" | .instances[0].labels["qcm-expires-at"] = "\(now + 60)"), want: {a: "live"}},
  {name: "a node VM goes with its cluster", in: (base("a") | .instances += [vm("node"; run("a") + {"goog-gke-node": ""})]), want: {a: "delete"}, delete: ["c-a", "vm-a"]},
  {name: "the disk of a node goes with its cluster", in: (base("a") | .disks += [disk("boot"; run("a") + {"goog-gke-node": ""})]), want: {a: "delete"}, delete: ["c-a", "vm-a"]},
  {name: "the disk of a claim is deleted", in: (base("a") | .disks += [disk("pvc"; run("a") + {"goog-gke-volume": ""})]), want: {a: "delete"}, delete: ["c-a", "vm-a", "pvc"]},
  {name: "the volume label wins over the node label", in: (base("a") | .disks += [disk("pvc"; run("a") + {"goog-gke-node": "", "goog-gke-volume": ""})]), want: {a: "delete"}, delete: ["c-a", "vm-a", "pvc"]},
  {name: "a VM with deletion protection", in: (base("a") | .instances[0].deletionProtection = true), want: {a: "report"}, reason: "has deletion protection"},
  {name: "a VM without deletion protection", in: (base("a") | .instances[0].deletionProtection = false), want: {a: "delete"}},
  {name: "a node VM without a cluster of the run", in: (base("a") | .clusters = [] | .instances += [vm("node"; run("a") + {"goog-gke-node": ""})]), want: {a: "report"}, reason: "the run has no cluster"},
  {name: "the disk of a node with only a cluster of another run", in: (base("a") | .clusters = [cluster("c-b"; run("b"))] | .disks += [disk("boot"; run("a") + {"goog-gke-node": ""})]), want: {a: "report", b: "delete"}, reason: "the run has no cluster"},
  {name: "the order of deletion", in: (base("a") | .disks += [disk("d"; run("a"))] | .addresses += [address("ip"; run("a"))] | .rules += [rule("fr"; run("a"))]),
    want: {a: "delete"}, delete: ["c-a", "fr", "vm-a", "d", "ip"]},
  {name: "a disk that is being deleted", in: (base("a") | .disks += [disk("d"; run("a")) | .status = "DELETING"]), want: {a: "delete"}, delete: ["c-a", "vm-a"]},
  {name: "a cluster that is being deleted", in: (base("a") | .clusters[0].status = "STOPPING"), want: {a: "delete"}, delete: ["vm-a"]},
  {name: "no creation time at all", in: (base("a") | .instances[0] |= del(.creationTimestamp) | .clusters[0] |= del(.createTime)), want: {a: "report"}, reason: "creation time"},
  {name: "a resource of the same stack without run labels", in: (base("a") | .disks += [disk("d"; {tenant: "t", stage: "s", environment: "env-a"})]), want: {a: "report"}, reason: "of the same stack has no valid run tags"},
  {name: "a resource without labels", in: (base("a") | .disks += [disk("d"; {})]), want: {a: "delete"}},
  {name: "a resource of a customer stack", in: (base("a") | .disks += [disk("d"; {"managed-by": managed_by, tenant: "t", stage: "prod", environment: "prod"})]), want: {a: "delete"}}
  ;

def failed_decisions($table):
  cases as $c
  | ([scan($table; $c.in) | sweep_plan($table; opts; [])] | if length == 1 then .[0] else error("\($c.name): \(length) plans") end) as $p
  | ($p.runs | map({(.run_id): .decision}) | add // {}) as $got
  | (select($got != $c.want) | "\($c.name): \($got), expected \($c.want)"),
    (select($c.reason != null and ([$p.runs[].reasons[]] | any(contains($c.reason)) | not)) | "\($c.name): no reason with \($c.reason): \([$p.runs[].reasons[]])"),
    (select($c.delete != null and [$p.runs[].delete[].id | split("/") | last] != $c.delete) | "\($c.name): deletes \([$p.runs[].delete[].id | split("/") | last]), expected \($c.delete)"),
    (select(any($p.runs[]; .decision == "delete" and .reasons != [])) | "\($c.name): delete in spite of a reason");

def check($name; ok): if [ok] == [true] then empty else "\($name): failed" end;

def failed_details($table):
  scan($table; base("a") | .disks += [disk("pvc"; run("a") + {"goog-gke-volume": ""}), disk("boot"; run("a") + {"goog-gke-node": ""})]
    | .instances += [vm("node"; run("a") + {"goog-gke-node": ""})] | .addresses += [address("ip"; run("a"))]) as $items
  | ($items | map({(.id | split("/") | last): .}) | add) as $i
  | check("types"; ($i | map_values(.type)) == {"vm-a": "google_compute_instance", "c-a": "google_container_cluster", pvc: "google_compute_disk", boot: "google_container_node_pool",
      node: "google_container_node_pool", ip: "google_compute_address"}),
    check("the place of a zone and of a region"; [$i["vm-a"].region, $i.ip.region] == ["us-central1", "us-central1"]),
    check("the labels are the tags, the time is in epoch seconds"; $i["vm-a"].tags == run("a") and $i["vm-a"].created == now - 10800 and $i["c-a"].created == now - 10800),
    check("a global address"; [gcp_items($table; [{items: {}}]; [{items: {}}]; [{items: {global: {addresses: [address("g"; {})]}}}]; [{items: {}}]; [{}])[].region] == ["global"]),
    check("a disk and a cluster that are being deleted are pending";
      [scan($table; base("a") | .disks += [disk("d"; run("a")) | .status = "DELETING"] | .clusters[0].status = "STOPPING")[] | .state] | sort == ["alive", "pending", "pending"]),
    check("a repeated entry counts once"; scan($table; base("a") | .instances += .instances | .clusters += .clusters) | length == 2),
    check("an entry that changed stops the scan"; [try scan($table; base("a") | .instances += [vm("vm-a"; {})]) catch .]
      | length == 1 and (.[0] | type == "string" and contains("changed while the lists were read"))),
    check("nothing has a stop"; [$i[].stops[]] == []),
    check("a type that is not in the table names this table"; [[{type: "unknown", id: "x", region: "r", tags: run("a"), created: (now - 10800), state: "alive", used_by: []}] | sweep_plan($table; opts; []).runs[].reasons[]]
      | any(contains("taskfiles/sweep-gcp.json"))),
    check("the node group is covered"; [$table[] | select(.type == "google_container_node_pool" and .action == "covered")] | length == 1);

def failed_options:
  def bad($name; f; $want): ([try f catch .]) as $got | check("options: \($name)"; $got | length == 1 and (.[0] | type) == "string" and (.[0] | contains($want)));
  check("options of a project"; options("gcp"; "dedicated"; project; "2"; "60"; project; now) == {now: now, account: project, scope: "dedicated", allowed_accounts: [project], max_runs: 2, max_resources: 60, cloud: "gcp"}),
  bad("an AWS account"; options("gcp"; "dedicated"; "111122223333"; "2"; "60"; project; now); "ALLOWED_ACCOUNTS must list project ids"),
  bad("a project with capitals"; options("gcp"; "dedicated"; "Qcm-test"; "2"; "60"; project; now); "ALLOWED_ACCOUNTS"),
  bad("a line break after a project"; options("gcp"; "dedicated"; "\(project)\n"; "2"; "60"; project; now); "ALLOWED_ACCOUNTS");

def failed_pages:
  def warned($code): {items: {"zones/z": {warning: {code: $code}}}};
  check("a page of scopes without results"; [warned("NO_RESULTS_ON_PAGE") | compute_page_problem] == []),
  check("another warning"; [warned("UNREACHABLE") | compute_page_problem] == ["warning UNREACHABLE"]),
  check("a warning of the whole answer"; [{items: {}, warning: {code: "PARTIAL_SUCCESS"}} | compute_page_problem] == ["warning PARTIAL_SUCCESS"]),
  check("unreachable places"; [{items: {}, unreachables: ["zones/z"]} | compute_page_problem] == ["unreachable: zones/z"]),
  check("no places at all"; [{} | compute_page_problem] == ["the answer has no list"]),
  check("a list of clusters"; [{clusters: []}, {} | container_page_problem] == []),
  check("missing zones"; [{clusters: [], missingZones: ["z"]} | container_page_problem] == ["missing zones: z"]),
  check("the next page by token"; [{nextPageToken: "a b"} | next_token("https://x/y"), next_token("https://x/y?maxResults=5")] == ["https://x/y?pageToken=a%20b", "https://x/y?maxResults=5&pageToken=a%20b"]),
  check("no next page"; [{items: {}}, {nextPageToken: ""} | next_token("https://x/y")] == [] and [{nextPageToken: "t"} | no_next] == []);

[failed_decisions($table[0]), failed_details($table[0]), failed_options, failed_pages]
| if . == [] then empty else "\(join("\n"))\n" | halt_error(1) end
