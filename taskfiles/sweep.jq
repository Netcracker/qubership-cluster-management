# Functions of `task cloud:sweep:plan` (taskfiles/sweep.yml): pure JSON in and out, no cloud access, so the cases in
# taskfiles/testdata/sweep cover them. Use: jq -L taskfiles 'include "sweep"; ...'.
# An item is {type, id, region, tags, created, state}: created in epoch seconds or null, state "pending" for a resource
# that is already being deleted. It may have stops, [{why, id}]: reasons to leave the whole run alone.

def managed_by: "qubership-cluster-management";
def run_keys: ["qcm-expires-at", "qcm-flow", "qcm-owner", "qcm-run-id"];
def grace: 3600; # the normal destroy and its one repeat finish first
# The longest life of a flow, from the first resource of the run to its expiry, with an hour for a slow start.
def longest_life: {nightly: 21600, dev: 90000};

# The whole text, without a final newline that "$" would accept.
def whole($re): test("\\A(?:\($re))\\z");
def name: whole("[a-z0-9][a-z0-9_-]{0,62}");
# Text of the account for a terminal or a log: a tag can hold escape sequences and line breaks.
def safe_id: whole("[A-Za-z0-9:/._@=,+-]+");
def shown: tostring | if safe_id then . else gsub("[^ -~]"; "?") | @json end;

# "2026-12-15T09:44:35.420000+02:00" -> epoch seconds. The AWS CLI prints fractions and the offset of its time zone.
# A time in another form stops the scan: the resource must not disappear from the plan.
def epoch:
  . as $time
  | (capture("\\A(?<d>[0-9-]{10}T[0-9:]{8})([.][0-9]+)?(?<z>Z|(?<s>[+-])(?<h>[0-9]{2}):?(?<m>[0-9]{2}))\\z")
      // error("unknown time format: \($time | shown)"))
  | (.d + "Z" | fromdateiso8601)
    - (if .z == "Z" then 0 else (if .s == "-" then -1 else 1 end) * ((.h | tonumber) * 3600 + (.m | tonumber) * 60) end);

# The problems of a type table as strings; $types: the resource types that the modules declare.
def table_problems($types):
  . as $t | (map({(.type): .}) | add) as $by
  | ($types - map(.type) | .[] | "\(.): declared in a module, not in the table"),
    ($t | group_by(.type)[] | select(length > 1) | "\(.[0].type): listed twice"),
    ($t[]
      | (select(.implicit != true and [.type] - $types != []) | "\(.type): in the table, declared in no module"),
        (select(.action | IN("delete", "report", "covered") | not) | "\(.type): unknown action \(.action)"),
        (select(.action == "delete" and .arn == null) | "\(.type): delete needs arn, the scan cannot find it"),
        (select(.action == "report" and .arn == null and .note == null) | "\(.type): report without arn needs a note"),
        (select(.action == "covered" and ($by[.by // ""].action | IN("delete", "report") | not))
          | "\(.type): covered by \(.by), which is neither delete nor report"));

# Items of an AWS scan. $tagged: ResourceTagMappingList entries; $ec2: {region, tags} per region, as describe-tags lists
# them; $iam: {arn, tags, created}; $facts: {key, created, state, encrypts} (key: the id for EC2, else the ARN) of every instance,
# volume, cluster, load balancer, target group and key. A cluster, load balancer, target group or key without a fact, or
# a terminated instance, is gone: the tagging API lists a deleted resource for some time. For EC2 its answer is not used
# at all. An instance has no creation time: its launch time moves with every start.
# $caller: {account, arn} of STS, whose ARN names the partition (aws, aws-cn, aws-us-gov).
def aws_items($table; $caller; $tagged; $ec2; $iam; $facts):
  ($facts | map({(.key): .}) | add // {}) as $f | ([$iam[].arn]) as $iam_arns
  # $iam first: the tagging API may list the same resource, without its creation time.
  | ($iam + ($tagged | map({arn: .ResourceARN, tags: .Tags} | select(.arn | split(":")[2] != "ec2")))
      + [$ec2[] | .region as $region | .tags | group_by(.ResourceId)[]
          | {arn: "arn:\($caller.arn | split(":")[1]):ec2:\($region):\($caller.account):\(.[0].ResourceType)/\(.[0].ResourceId)", tags: .}])
  | map(.tags |= (. // [] | map({(.Key): .Value}) | add // {}))
  | unique_by(.arn)
  | map(
      (.arn | split(":")) as $p | ($p[5:] | join(":")) as $name | "\($p[2]):\($name)" as $short
      | (if $p[2] == "ec2" then ($name | split("/") | last) else .arn end) as $key
      | ([$table[] | select(.arn != null and (.arn as $re | $short | test($re)))][0].type // "unknown") as $type
      | ($f[$key]) as $fact
      # What the tagging API still lists after its deletion.
      | select(if $type | IN("aws_iam_role", "aws_iam_user", "aws_iam_openid_connect_provider") then .arn | IN($iam_arns[])
          elif $fact == null then $type | IN("aws_eks_cluster", "aws_eks_node_group", "aws_lb", "aws_lb_target_group", "aws_kms_key") | not
          else $fact.state != "terminated" end)
      | {type: $type, id: .arn, region: $p[3], tags,
         # A cluster may name its key by an alias; nobody knows then which key it uses, so no key counts as proven.
         used_by: [$f[] | .key as $cluster | .encrypts // [] | if index([$key]) then $cluster elif any(contains(":key/") | not) then "a key by another name" else empty end],
         created: (($fact.created // .created) | if . == null then null else epoch end),
         state: (if $fact.state == "PendingDeletion" then "pending" else "alive" end)});

# The runs of regions that are not in REGIONS, as [{region, run_id}]; input as for aws_items, limited to the run id tag.
# The tagging API lists IAM resources, which have no region, in one of the regions: they belong to every region.
def runs_elsewhere($tagged; $ec2):
  [($tagged[] | {region: (.ResourceARN | split(":")[3]), tag: .Tags[]}), ($ec2[] | {region, tag: .tags[]})
    | select(.region != "" and .tag.Key == "qcm-run-id") | {region, run_id: .tag.Value}] | unique;

# The first table entry whose arn pattern matches $name, or null.
def table_entry($table; $name): [$table[] | select(.arn != null and (.arn as $re | $name | test($re)))][0];

# Azure spells ids in different cases in different lists: "/subscriptions/s/resourceGroups/g/..." -> "/subscriptions/s/resourcegroups/g",
# null for an id outside a group.
def azure_group_key: ascii_downcase | [capture("\\A(?<g>/subscriptions/[^/]+/resourcegroups/[^/]+)(/|\\z)")] | .[0].g;

# The items without those that two pages repeat. One that is there with other tags too changed while the pages were
# read: it stops the scan, because only one of the two is true.
def once: unique_by([(.id | ascii_downcase), .tags])
  | (group_by(.id | ascii_downcase) | map(select(length > 1) | .[0].id)) as $changed
  | if $changed == [] then . else error("\($changed[0] | shown) changed while the lists were read, start the task again") end;

# Items of an Azure scan. $groups, $resources and $locks are the pages of the three lists. What is deleted is a
# resource group with everything in it, so each resource is an item too and the rules for a run apply to it. A
# resource of a run in a group that is not of this run is "elsewhere": it stays. A group that AKS made for the nodes
# of a cluster goes with the cluster, so the group of the cluster takes over its stops, whatever tags it has itself;
# AKS puts things without tags into it. Stops of a group: a node group with other run tags, a resource of another run
# or of none (a child resource without our tags is part of its parent), a resource of a type that the table only
# reports, a cluster in a node group (its own node group would be unseen), a lock on the group, in it or on the
# subscription, or a manager that is not a cluster of the run.
def azure_items($table; $groups; $resources; $locks):
  ([$groups[].value[] | (.tags // {}) as $tags
    | {id, location, tags: $tags, run: $tags["qcm-run-id"], by: (.managedBy // "" | ascii_downcase), managedBy,
       key: (.id | azure_group_key // error("unexpected id of a group: \(shown)")), state: (if .properties.provisioningState == "Deleting" then "pending" else "alive" end)}] | once) as $all
  | ($all | map({(.key): .}) | add // {}) as $by_key
  | ([$resources[].value[] | (.tags // {}) as $tags
    | {id, location, tags: $tags, run: $tags["qcm-run-id"], group: (.id | azure_group_key // ""), type: (.type | ascii_downcase), created: (.createdTime | if . == null then null else epoch end),
       marked: any($tags | keys[]; startswith("qcm-") or IN("managed-by", "tenant", "stage", "environment"))}
    | .child = (.type | split("/") | length > 2)] | once) as $res
  | ([$res[] | select(.type == "microsoft.containerservice/managedclusters") | {(.id | ascii_downcase): .group}] | add // {}) as $cluster_group
  | def node: .run != null and $by_key[$cluster_group[.by] // ""].run == .run;
    [($all[] | . as $g | node as $node
      | {type: (if $node then "azure_node_resource_group" else "azurerm_resource_group" end), id, region: .location, tags, used_by: [], created: null, state,
         stops: (if .run == null or $node then [] else
           [(select(.by != "") | {why: "is managed by something that is not a cluster of this run", id: .managedBy}),
            (., ($all[] | select($cluster_group[.by] == $g.key)) | . as $in | ($in.key != $g.key) as $nodes
              | (select($nodes and .run != $g.run) | {why: "has a node group without the tags of this run", id}),
                ($res[] | select(.group == $in.key)
                  | (select(.run != $g.run and (.marked or ((.child or $nodes) | not))) | {why: "holds a resource of no run or of another run", id}),
                    (select(table_entry($table; .type).action == "report") | {why: "holds a resource that is never deleted", id}),
                    (select($nodes and .type == "microsoft.containerservice/managedclusters") | {why: "has a cluster in the group of its nodes", id})),
                ($locks[].value[] | select(.id | azure_group_key | . == $in.key) | {why: "has a lock", id})),
            ($locks[].value[] | select(.id | azure_group_key | . == null) | {why: "has a lock", id})][:5] end)}),
    ($res[] | ($by_key[.group] // {run: null, by: "", state: "alive"}) as $g
      | {type: (if .run != null and .run != $g.run then "azure_resource_elsewhere"
           else table_entry($table; .type).type // (if $g | node then "azure_node_resource_group" elif .child then "azure_child_resource" else "unknown" end) end),
         id, region: .location, tags, used_by: [], created, state: $g.state, stops: []})];

# The resources of a list of GCE pages: the lists are under the name of their scope, "zones/z", "regions/r" or "global".
def compute_list($pages; $key): [$pages[].items | to_entries[] | .key as $scope | (.value[$key] // [])[] | . + {scope: $scope}];

# Items of a GCP scan; labels are the tags. A VM or disk of a node pool is covered by the cluster of the same run,
# without one it is a stop; a disk that carries the volume label of GKE belongs to a claim and is not covered. A VM
# with deletion protection is a stop.
def gcp_items($table; $instances; $disks; $addresses; $rules; $clusters):
  def region: if startswith("zones/") then .[6:] | sub("-[a-z]\\z"; "") elif startswith("regions/") then .[8:] else . end;
  ([$clusters[] | (.clusters // [])[] | .resourceLabels["qcm-run-id"]? // empty]) as $cluster_runs
  | def item($short; $r; $state):
    {type: (table_entry($table; $short).type // "unknown"), id: $r.selfLink, region: ($r.scope | region), tags: ($r.labels // {}), used_by: [],
     stops: [(select($short | endswith(":node")) | select([$r.labels["qcm-run-id"]] - $cluster_runs != []) | {why: "belongs to a node pool, but the run has no cluster"}),
       (select($r.deletionProtection == true) | {why: "has deletion protection"})],
     created: ($r.creationTimestamp | if . == null then null else epoch end), state: $state};
  def node: .labels // {} | has("goog-gke-node");
  def node_disk: .labels // {} | has("goog-gke-node") and (has("goog-gke-volume") | not);
  def suffix($node): if $node then ":node" else "" end;
  [(compute_list($instances; "instances")[] | item("compute:instances\(suffix(node))"; .; "alive")),
   (compute_list($disks; "disks")[] | item("compute:disks\(suffix(node_disk))"; .; if .status == "DELETING" then "pending" else "alive" end)),
   (compute_list($addresses; "addresses")[] | item("compute:addresses"; .; "alive")),
   (compute_list($rules; "forwardingRules")[] | item("compute:forwardingRules"; .; "alive")),
   ($clusters[] | (.clusters // [])[]
     | {type: (table_entry($table; "container:clusters").type // "unknown"), id: .selfLink, region: .location, tags: (.resourceLabels // {}), used_by: [],
        created: (.createTime | if . == null then null else epoch end), state: (if .status == "STOPPING" then "pending" else "alive" end), stops: []})] | once;

# What is wrong with one page of an answer, as text, or nothing. A page that may hide a part of the list stops the
# scan: a missing part would look clean.
def azure_page_problem: if (.value | type) != "array" then "the answer has no list" else empty end;
def compute_page_problem:
  if (.items | type) != "object" then "the answer has no list"
  elif (.unreachables // []) != [] then "unreachable: \(.unreachables | map(shown) | join(", "))"
  else ([.warning, (.items[] | .warning)][] | select(. != null and .code != "NO_RESULTS_ON_PAGE") | "warning \(.code | shown)") end;
def container_page_problem:
  if (.clusters // [] | type) != "array" then "the answer has no list"
  elif (.missingZones // []) != [] then "missing zones: \(.missingZones | map(shown) | join(", "))"
  else empty end;

# The URL of the next page of an answer, or nothing. $url: the first URL.
def next_link: .nextLink // empty | select(. != "");
def next_token($url): .nextPageToken // empty | select(. != "") | "\($url)\(if $url | contains("?") then "&" else "?" end)pageToken=\(@uri)";
def no_next: empty;

# The tags that decide about a resource and differ now from the plan, as strings. $now: [{Key, Value}].
def tags_changed($plan; $now):
  ($now | map({(.Key): .Value}) | add // {}) as $tags
  | ((run_keys + ["managed-by", "tenant", "stage", "environment"])[], ($tags | keys[] | select(startswith("qcm-") and (IN(run_keys[]) | not))))
  | select($plan[.] != $tags[.] or $plan[.] == null) | "\(shown) is \($tags[.] | shown), the plan has \($plan[.] | shown)";

def run_tags_valid:
  ([keys[] | select(startswith("qcm-"))] == run_keys) and .["managed-by"] == managed_by
  and (.["qcm-run-id"] | name) and (.["qcm-owner"] | name)
  and (.["qcm-flow"] | IN("nightly", "dev")) and (.["qcm-expires-at"] | whole("[1-9][0-9]{9}"));

def stack: [.tags.tenant, .tags.stage, .tags.environment] | if any(. == null) then null else join("/") end;
# The ids of the accounts of a cloud: the pattern and what to call them. An AWS account has 12 digits, an Azure
# subscription a lower-case GUID, a GCP project 6 to 30 characters.
def account_ids: {aws: ["[0-9]{12}", "account ids of 12 digits"],
  azure: ["[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", "subscription ids (lower-case GUIDs)"],
  gcp: ["[a-z][a-z0-9-]{4,28}[a-z0-9]", "project ids"]};

# The options of the task, strings from the environment. A value that is not understood stops the task.
def options($cloud; $scope; $accounts; $max_runs; $max_resources; $account; $now):
  ($accounts | [splits("[ ,]+") | select(. != "")]) as $allowed
  | if ($scope | IN("shared", "dedicated") | not) then error("SCOPE must be shared or dedicated, not \"\($scope)\"")
    elif ($max_runs | whole("[0-9]{1,3}") | not) then error("MAX_RUNS must be a number, not \"\($max_runs)\"")
    elif ($max_resources | whole("[0-9]{1,4}") | not) then error("MAX_RESOURCES must be a number, not \"\($max_resources)\"")
    elif ($allowed | all(whole(account_ids[$cloud][0])) | not) then error("ALLOWED_ACCOUNTS must list \(account_ids[$cloud][1])")
    else {now: ($now | floor), account: $account, scope: $scope, allowed_accounts: $allowed, max_runs: ($max_runs | tonumber),
      max_resources: ($max_resources | tonumber)} + (if $cloud == "aws" then {} else {cloud: $cloud} end) end;
def options($scope; $accounts; $max_runs; $max_resources; $account; $now): options("aws"; $scope; $accounts; $max_runs; $max_resources; $account; $now);

def counts: group_by(.type) | map({(.[0].type): length}) | add // {};

# The plan of a list of items. $o: the options; $elsewhere: runs_elsewhere. Only a run with the decision "delete"
# may ever be deleted, and only its "delete" list; every doubt makes the whole run "report".
def sweep_plan($table; $o; $elsewhere):
  ($table | map({(.type): .action}) | add) as $action
  | ($table | to_entries | map({(.value.type): .key}) | add) as $order
  # A resource with the tags of a stack counts for the check of that stack even without managed-by.
  | map(. + {stack: stack}
      | select(.tags["managed-by"] == managed_by or .stack != null or any(.tags | keys[]; startswith("qcm-")))) as $all
  | ($all | map(select(.state != "pending")
      | . + {kind: (if .tags | run_tags_valid then "run"
          elif any(.tags | keys[]; startswith("qcm-")) then "malformed" else "untagged" end)})) as $alive
  | ($alive | map(select(.kind == "run")) | group_by(.tags["qcm-run-id"]) | map(
      . as $items | .[0].tags["qcm-run-id"] as $id
      | (map(.stack) | unique) as $stacks
      | (map(.tags["qcm-expires-at"] | tonumber) | unique) as $expires
      | (map(.created | values) | min) as $first
      | map(select($action[.type] == "delete")) as $candidates
      # A key goes only when it encrypts the secrets of a cluster and every such cluster goes too. What another key
      # encrypts may stay and be unreadable without it: a backup vault, a package domain, or something unseen.
      | ($candidates | map(select(.type != "aws_kms_key" or (.used_by != [] and .used_by - ($candidates | map(.id)) == [])))
          | sort_by($order[.type], .id)) as $delete
      | ($o.now > $expires[0] + grace) as $due
      | [ (select($o.scope != "dedicated") | "the account is shared"),
          (select([$o.account] - $o.allowed_accounts != []) | "account \($o.account) is not in ALLOWED_ACCOUNTS"),
          (select(($delete | length) > $o.max_resources) | "it has \($delete | length) resources to delete, MAX_RESOURCES is \($o.max_resources)"),
          ($elsewhere[] | select(.run_id == $id) | "region \(.region | shown), which is not in REGIONS, has resources of it"),
          (select($stacks | any(. == null)) | "a resource has no tenant, stage or environment tag"),
          # The modules write these tags in this form, so another one is not from them.
          (select(any(.[].tags | .tenant, .stage, .environment | values; whole("[a-z0-9_-]{1,63}") | not)) | "a tenant, stage or environment tag has characters that the modules do not write"),
          (select($stacks | length > 1) | "its resources belong to several stacks"),
          ($alive[] | select(.stack != null and ([.stack] - $stacks == []) and (.kind != "run" or .tags["qcm-run-id"] != $id))
            | "\(.id | shown) of the same stack has \(if .kind == "run" then "run id \(.tags["qcm-run-id"])" else "no valid run tags" end)"),
          ($alive[] | select(.kind == "malformed" and .tags["qcm-run-id"] == $id) | "\(.id | shown) has this run id and malformed tags"),
          (select((map([.tags["qcm-expires-at"], .tags["qcm-owner"], .tags["qcm-flow"]]) | unique | length) > 1)
            | "its resources differ in expiry, owner or flow"),
          (select($first == null) | "no resource has a creation time, so the expiry cannot be checked"),
          (select($first != null and $expires[0] <= $first) | "it was created after its expiry"),
          (select($first != null and $expires[-1] > $first + longest_life[$items[0].tags["qcm-flow"]])
            | "the expiry is later than a \($items[0].tags["qcm-flow"]) run may live"),
          (.[] | select(.type == "unknown") | "\(.id | shown) is of a type that is not in taskfiles/sweep-\($o.cloud // "aws").json"),
          (.[] | .id as $id | .stops[]? | "\($id | shown) \(.why)\(if .id then ": \(.id | shown)" else "" end)"),
          (select($delete == []) | "nothing in it can be deleted by this tool")
        ] as $reasons
      | {run_id: $id, owner: .[0].tags["qcm-owner"], flow: .[0].tags["qcm-flow"], expires_at: $expires[0],
         decision: (if $due | not then "live" elif $reasons == [] then "delete" else "report" end),
         $reasons, stacks: ($stacks | map(. // "unknown")), count: length, types: counts,
         delete: ($delete | map({type, id, region, tags})),
         report: (map(select($action[.type] != "covered" and (.id | IN($delete[].id) | not))) | map({type, id, region}))}
    )) as $runs
  # Doubtful runs count too: many expired runs at once are a sign that something else is wrong.
  | ($runs | map(select(.decision != "live")) | length) as $due
  | {version: 1, created: $o.now, account: $o.account, scope: $o.scope, pending: (($all | length) - ($alive | length)),
     runs: ($runs | map(if .decision == "delete" and $due > $o.max_runs
       then .decision = "report" | .reasons = ["\($due) runs are due, MAX_RUNS is \($o.max_runs)"] else . end)
       # A list of things to delete exists only where the decision is delete.
       | map(if .decision == "delete" then . else .delete = [] end)),
     leftovers: ($alive | map(select(.kind == "malformed" or (.kind == "untagged" and $o.scope == "dedicated"
        and .tags["managed-by"] == managed_by))
       | {type, id, region, stack, reason: (if .kind == "malformed" then "run tags are incomplete or malformed" else "no run tags" end)}))};

# $deleted: the runs with the decision delete are gone, except for what is only reported.
def plan_needs_a_person($deleted):
  any(.runs[]; .decision == "report" or (.decision == "delete" and (($deleted | not) or .report != []))) or (.leftovers | length) > 0;

# One line for each run, type and region in the order of deletion: "run|type|region|id id ...". IAM has no region of its
# own; any will do. An id that the shell could misread stops the task.
def delete_rows:
  (.regions[0]) as $any
  | .runs[] | select(.decision == "delete") | .run_id as $run
  | reduce .delete[] as $d ([]; if $d.id | safe_id | not then error("unexpected id \($d.id | shown)")
      elif .[-1] | .type == $d.type and .region == $d.region then .[-1].ids += [$d.id]
      else . + [{type: $d.type, region: $d.region, ids: [$d.id]}] end)
  | .[] | "\($run)|\(.type)|\(if .region == "" then $any else .region end)|\(.ids | join(" "))";

# $now: [] when the resource is gone, else [{tags}] with a list of {Key, Value} or, for EKS, an object.
def state_now($id; $now):
  ([.runs[] | select(.decision == "delete") | .delete[] | select(.id == $id)] | if length == 1 then .[0].tags else error("\($id) is not in the plan") end) as $plan
  | if $now == [] then "gone" elif ($now | length) != 1 then "found \($now | length) times"
    else ([tags_changed($plan; $now[0].tags // [] | if type == "object" then to_entries | map({Key: .key, Value: .value}) else . end)]
      | if . == [] then "same" else join(", ") end) end;

def not_deleted($done):
  [.runs[] | select(.decision == "delete") | .delete[].id] - $done
  | select(. != []) | "\(length) resources of the plan are left:", "  " + .[];

def plan_summary:
  .created as $now
  | "account \(.account), scope \(.scope): \(.runs | length) runs, \(.leftovers | length) leftovers, \(.pending) resources already being deleted",
    (.runs[] | "\(.decision) \(.run_id) (\(.flow), \(.owner)): \(.count) resources of \(.stacks | map(shown) | join(", ")); "
      + (($now - .expires_at) / 60 | floor | if . < 0 then "expires in \(-.) min" else "expired \(.) min ago" end),
      (select(.decision != "live") | "  \(.types | to_entries | map("\(.key)=\(.value)") | join(" "))",
        (select(.decision == "delete" and .report != []) | "  would stay: \(.report | map(.id | shown) | join(", "))"),
        (.reasons[:5][] | "  not deleted: \(.)"), (select(.reasons | length > 5) | "  and \(.reasons | length - 5) more reasons"))),
    (.leftovers[:50][] | "leftover \(.id | shown) (\(.stack // "unknown" | shown)): \(.reason)"),
    (select(.leftovers | length > 50) | "and \(.leftovers | length - 50) more leftovers");
