# Cases of taskfiles/sweep.jq: exits 1 with one line per failed case, prints nothing when all pass (task test:sweep).
include "sweep";

def now: 1797329400;
def opts: {now: now, account: "111122223333", scope: "dedicated", allowed_accounts: ["111122223333"], max_runs: 3, max_resources: 5};
def tags($run; $expires): {"managed-by": managed_by, tenant: "t", stage: "s", environment: "env-\($run)",
  "qcm-run-id": $run, "qcm-owner": "nightly", "qcm-flow": "nightly", "qcm-expires-at": ($expires | tostring)};
def item($type; $id; $tags): {type: $type, id: $id, region: "us-east-1", tags: $tags, created: null, state: "alive", used_by: []};
# A run that expired two hours ago: a VPC (no creation time) and a volume created three hours ago.
def expired($run): tags($run; now - 7200) as $t
  | [item("aws_vpc"; "vpc-\($run)"; $t), (item("aws_ebs_volume"; "vol-\($run)"; $t) | .created = now - 10800)];
def customer: {"managed-by": managed_by, tenant: "t", stage: "prod", environment: "prod"};

# name, items, options, expected {run id: decision} and, optionally, text that a reason must contain.
def cases:
  ["an expired run is due", expired("a"), {}, {a: "delete"}],
  ["a run before its expiry", (expired("a") | map(.tags["qcm-expires-at"] = "\(now + 60)")), {}, {a: "live"}],
  ["a run 59 minutes after its expiry", (expired("a") | map(.tags["qcm-expires-at"] = "\(now - 3540)")), {}, {a: "live"}],
  ["a run 61 minutes after its expiry", (expired("a") | map(.tags["qcm-expires-at"] = "\(now - 3660)")), {}, {a: "delete"}],
  (["later", now + 60], ["much later", now + 900000], ["earlier", 1700000000] | . as [$when, $time]
    | ["one resource of an expired run with an expiry \($when)", (expired("a") | .[-1].tags["qcm-expires-at"] = "\($time | floor)"), {}, {a: "report"}, "differ in expiry"]),
  ["a shared account", expired("a"), {scope: "shared"}, {a: "report"}, "shared"],
  ["an account that is not allowed", expired("a"), {allowed_accounts: ["999999999999"]}, {a: "report"}, "ALLOWED_ACCOUNTS"],
  ["no allowed account at all", expired("a"), {allowed_accounts: []}, {a: "report"}, "ALLOWED_ACCOUNTS"],
  ["a resource of the same stack without run tags",
    expired("a") + [item("aws_subnet"; "subnet-x"; tags("a"; 0) | del(.["qcm-run-id", "qcm-owner", "qcm-flow", "qcm-expires-at"]))],
    {}, {a: "report"}, "subnet-x of the same stack has no valid run tags"],
  ["a resource of the same stack with another run id",
    expired("a") + (expired("b") | map(.tags.environment = "env-a")), {}, {a: "report", b: "report"}, "of the same stack has run id"],
  ["a resource with the tags of the stack only", expired("a") + [item("aws_subnet"; "subnet-x"; {tenant: "t", stage: "s", environment: "env-a"})],
    {}, {a: "report"}, "subnet-x of the same stack"],
  ["a live run in the same stack stays live, the old one is only reported",
    expired("a") + (expired("b") | map(.tags.environment = "env-a" | .tags["qcm-expires-at"] = "\(now + 60)")),
    {}, {a: "report", b: "live"}, "run id b"],
  ["another stack does not matter", expired("a") + [item("aws_vpc"; "vpc-c"; customer)], {}, {a: "delete"}],
  ["a resource of the run without its expiry",
    expired("a") + [item("aws_subnet"; "subnet-x"; tags("a"; 0) | del(.["qcm-expires-at"], .tenant))], {}, {a: "report"}, "malformed"],
  ["a fifth run tag", expired("a") + [item("aws_subnet"; "subnet-x"; tags("a"; now) + {"qcm-x": "1"})], {}, {a: "report"}, "malformed"],
  ["a resource without a stack tag", (expired("a") | .[0].tags |= del(.tenant)), {}, {a: "report"}, "no tenant"],
  ["resources that differ in expiry", (expired("a") | .[0].tags["qcm-expires-at"] = "\(now - 7100)"), {}, {a: "report"}, "differ"],
  ["one resource expired, one not", (expired("a") | .[0].tags["qcm-expires-at"] = "\(now + 7100)"), {}, {a: "report"}, "differ"],
  ["no creation time in the run", (expired("a") | map(.created = null)), {}, {a: "report"}, "creation time"],
  ["a nightly expiry moved by 7 hours", (expired("a") | .[1].created = now - 7200 - 25200), {}, {a: "report"}, "later than a nightly"],
  ["the same life is fine for dev", (expired("a") | .[1].created = now - 7200 - 25200 | map(.tags["qcm-flow"] = "dev")), {}, {a: "delete"}],
  ["a dev expiry moved by 26 hours", (expired("a") | .[1].created = now - 7200 - 93600 | map(.tags["qcm-flow"] = "dev")), {}, {a: "report"}, "later than a dev"],
  ["three due runs", (expired("a") + expired("b") + expired("c")), {}, {a: "delete", b: "delete", c: "delete"}],
  ["four due runs", (expired("a") + expired("b") + expired("c") + expired("d")), {},
    {a: "report", b: "report", c: "report", d: "report"}, "MAX_RUNS"],
  ["three due runs and a doubtful one", (expired("a") + expired("b") + expired("c") + (expired("d") | map(.created = null))), {},
    {a: "report", b: "report", c: "report", d: "report"}, "creation time"],
  ["one run id on two stacks", expired("a") + [item("aws_vpc"; "vpc-prod"; tags("a"; now - 7200) + {environment: "prod"})], {}, {a: "report"}, "several stacks"],
  ["a run created after its expiry", (expired("a") | .[1].created = now - 600), {}, {a: "report"}, "after its expiry"],
  ["six resources, the maximum is five", expired("a") + [range(4) | item("aws_subnet"; "subnet-\(.)"; tags("a"; now - 7200))], {}, {a: "report"}, "MAX_RESOURCES"],
  ["five resources", expired("a") + [range(3) | item("aws_subnet"; "subnet-\(.)"; tags("a"; now - 7200))], {}, {a: "delete"}],
  ["a run with resources in a region that is not listed", expired("far") + expired("a"), {}, {far: "report", a: "delete"}, "region eu-west-1"],
  ["a backup vault stays, the rest of its run goes",
    expired("a") + [item("aws_backup_vault"; "vault-a"; tags("a"; now - 7200)), item("aws_kms_key"; "key-a"; tags("a"; now - 7200))], {}, {a: "delete"}],
  ["only a key that no cluster of the run uses", (expired("a") | map(.type = "aws_kms_key")), {}, {a: "report"}, "nothing in it"],
  ["a resource of an unknown type", expired("a") + [item("unknown"; "nat-1"; tags("a"; now - 7200))], {}, {a: "report"}, "nat-1 is of a type"],
  ["the network interface of a node goes with its instance", expired("a") + [item("aws_network_interface"; "eni-1"; tags("a"; now - 7200))], {}, {a: "delete"}],
  ["an image repository stays without a word about keys", expired("a") + [item("aws_ecr_repository"; "repo-1"; tags("a"; now - 7200))], {}, {a: "delete"}],
  ["only a type that is never deleted", (expired("a") | map(.type = "aws_ecr_repository")), {}, {a: "report"}, "nothing in it"],
  ["a pending key of an older run in the same stack",
    expired("a") + [item("aws_kms_key"; "key-b"; tags("b"; now - 99999) | .environment = "env-a") | .state = "pending"], {}, {a: "delete"}],
  ["run tags without managed-by", (expired("a") | map(.tags |= del(.["managed-by"]))), {}, {}],
  ["a malformed expiry", (expired("a") | map(.tags["qcm-expires-at"] = "2026-12-15")), {}, {}],
  (("a\n", "x\na", "a\u001b[2K", "a b") as $bad
    | ["a run id with \($bad | @json)", (expired("a") | map(.tags["qcm-run-id"] = $bad)), {}, {}],
      ["an owner with \($bad | @json)", (expired("a") | map(.tags["qcm-owner"] = $bad)), {}, {}],
      ["an environment with \($bad | @json)", (expired("a") | map(.tags.environment = $bad)), {}, {a: "report"}, "characters that the modules do not write"]),
  ["an expiry with a line break", (expired("a") | map(.tags["qcm-expires-at"] += "\n")), {}, {}],
  ["a customer stack", [item("aws_vpc"; "vpc-c"; customer)], {}, {}],
  ["nothing of ours", [item("aws_vpc"; "vpc-x"; {Name: "x"})], {}, {}];

def failed_decisions($table):
  cases as [$name, $items, $opts, $want, $reason]
  | ([$items | sweep_plan($table; opts + $opts; [{region: "eu-west-1", run_id: "far"}])] | if length == 1 then .[0] else error("\($name): \(length) plans") end) as $p
  | ($p.runs | map({(.run_id): .decision}) | add // {}) as $got
  | (select($got != $want) | "\($name): \($got), expected \($want)"),
    (select($reason != null and ([$p.runs[].reasons[]] | any(contains($reason)) | not)) | "\($name): no reason with \($reason): \([$p.runs[].reasons[]])"),
    (select(any($p.runs[]; .decision != "delete" and .delete != [])) | "\($name): a delete list without the decision delete"),
    (select(any($p.runs[]; .decision == "delete" and .reasons != [])) | "\($name): delete in spite of a reason");

def check($name; ok): if [ok] == [true] then empty else "\($name): failed" end;

def failed_details($table):
  (expired("a") + [item("aws_iam_user"; "user-1"; tags("a"; now - 7200)), item("aws_ecr_repository"; "repo-1"; tags("a"; now - 7200)),
    item("aws_security_group"; "sg-1"; tags("a"; now - 7200))] | sweep_plan($table; opts; [])) as $p
  | check("the delete list is in the order of the table"; [$p.runs[0].delete[].id] == ["vol-a", "sg-1", "vpc-a"]),
    check("report types are reported, not deleted"; [$p.runs[0].report[].id] == ["user-1", "repo-1"]),
    check("the plan names the stacks and the count"; $p.runs[0].stacks == ["t/s/env-a"] and $p.runs[0].count == 5),
    check("the delete list keeps the tags to compare"; $p.runs[0].delete[0].tags == tags("a"; now - 7200)),
    check("the summary shows what would stay"; [$p | plan_summary] | any(. == "  would stay: user-1, repo-1")),
    check("a due run needs a person"; $p | plan_needs_a_person(false)),
    check("a due run in which nothing stays needs a person until it is gone"; $p | .runs[0].report = [] | plan_needs_a_person(false)),
    check("a deleted run needs a person for what stays"; $p | plan_needs_a_person(true)),
    check("a deleted run needs nobody"; $p | .runs[0].report = [] | plan_needs_a_person(true) | not),
    check("the rows to delete"; [$p + {regions: ["eu-west-1"]} | delete_rows] == ["a|aws_ebs_volume|us-east-1|vol-a", "a|aws_security_group|us-east-1|sg-1", "a|aws_vpc|us-east-1|vpc-a"]),
    check("rows are grouped, IAM gets a region"; [{regions: ["eu-west-1"], runs: [{run_id: "a", decision: "delete", delete: [{type: "x", region: "", id: "1"}, {type: "x", region: "", id: "2"}]},
      {run_id: "b", decision: "report", delete: [{type: "x", region: "", id: "3"}]}]} | delete_rows] == ["a|x|eu-west-1|1 2"]),
    check("the summary cannot be forged"; [expired("a")[0] | .id = "vpc-\u001b[2K\u009b\nlive" | .tags.environment = "e\ndelete z" | .tags |= del(.["qcm-owner"])] as $i
      | [$i | sweep_plan($table; opts; []) | plan_summary] | length == 2 and (.[1] | test("\\A[ -~]+\\z"))),
    check("the summary of a run cannot be forged"; [expired("a") | map(.tags.environment = "e\ndelete z") | .[0].id = "vpc\u001b", .[1].type = "unknown" | .[]] as $i
      | [[$i[0:2], $i[2:4]][] | sweep_plan($table; opts; []) | plan_summary | test("\\A[ -~]+\\z")] | all),
    ({"would stay": "aws_ecr_repository", "is of a type": "unknown"} | to_entries[] as $c | check("a resource cannot forge \"\($c.key)\""; [expired("a") | . + [.[0] | .type = $c.value | .id = "r\u001b\ndelete z"] | sweep_plan($table; opts; []) | plan_summary] as $s
      | ($s | any(contains($c.key))) and ($s | all(test("\\A[ -~]+\\z"))))),
    check("an id with a line break"; [try ({regions: ["r"], runs: [{run_id: "a", decision: "delete", delete: [{type: "x", region: "r", id: "a\n"}]}]} | delete_rows) catch .] == ["unexpected id \"a?\""]),
    check("an id with a shell character"; [try ({regions: ["r"], runs: [{run_id: "a", decision: "delete", delete: [{type: "x", region: "r", id: "a$(b)"}]}]} | delete_rows) catch .] == ["unexpected id \"a$(b)\""]),
    check("the state of a resource"; [$p | state_now("vol-a"; []), state_now("vol-a"; [{tags: tags("a"; now - 7200)}]), (state_now("vol-a"; [{tags: null}]) | contains("managed-by is null"))] == ["gone", "same", true]),
    check("an id that stands for two resources"; [$p | state_now("vol-a"; [range(2) | {tags: tags("a"; now - 7200)}])] == ["found 2 times"]),
    check("a resource that is not in the plan"; [try ($p | state_now("user-1"; [])) catch .] == ["user-1 is not in the plan"]),
    check("what is left"; [$p | not_deleted(["vol-a", ""])] == ["2 resources of the plan are left:", "  sg-1", "  vpc-a"] and ([$p | not_deleted(["vol-a", "sg-1", "vpc-a"])] == [])),
    check("the summary shows run, stack and count"; [$p | plan_summary] | any(. == "delete a (nightly, nightly): 5 resources of t/s/env-a; expired 120 min ago")),
    ([item("aws_vpc"; "vpc-c"; customer), item("aws_vpc"; "vpc-x"; {Name: "x"}),
        item("aws_vpc"; "vpc-y"; customer | del(.["managed-by"]))] as $c
      | check("a dedicated account reports a resource without run tags"; [$c | sweep_plan($table; opts; []).leftovers[].id] == ["vpc-c"]),
        check("a shared account does not"; $c | sweep_plan($table; opts + {scope: "shared"}; []) | .leftovers == [] and (plan_needs_a_person(false) | not))),
    ([item("aws_vpc"; "vpc-h"; {"qcm-run-id": "h"})] | check("half a set of run tags is a leftover in every scope";
      sweep_plan($table; opts + {scope: "shared"}; []) | .leftovers[0].id == "vpc-h" and plan_needs_a_person(false))),
    (expired("a") | map(.tags["qcm-expires-at"] = "\(now + 60)") | check("a live run needs nobody"; sweep_plan($table; opts; []) | plan_needs_a_person(false) | not));

def failed_keys($table):
  def key($id; $used_by): item("aws_kms_key"; $id; tags("a"; now - 7200)) | .used_by = $used_by;
  def cluster($run): item("aws_eks_cluster"; "cluster-\($run)"; tags($run; now - 7200)) | .created = now - 10800;
  def ids($items): [$items | sweep_plan($table; opts; []).runs[] | select(.run_id == "a") | [.delete[].id], [.report[].id]];
  check("only the key of the cluster goes, after the cluster"; ids([key("k-vault"; []), key("k-a"; ["cluster-a"]), cluster("a"),
    item("aws_backup_vault"; "vault-a"; tags("a"; now - 7200))]) == [["cluster-a", "k-a"], ["k-vault", "vault-a"]]),
  check("a key that a cluster of another run uses"; ids([key("k-b"; ["cluster-b"]), cluster("a", "b")]) == [["cluster-a"], ["k-b"]]),
  check("a key that a cluster without tags uses too"; ids([key("k-a"; ["cluster-a", "cluster-x"]), cluster("a")]) == [["cluster-a"], ["k-a"]]),
  (aws_items($table; {account: "1", arn: "arn:aws:iam::1:user/u"}; [("k1", "k2") | {ResourceARN: "arn:aws:kms:r:1:key/\(.)", Tags: []}]; []; [];
      [("k1", "k2") | {key: "arn:aws:kms:r:1:key/\(.)"}] + [{key: "c1", encrypts: ["arn:aws:kms:r:1:key/k1"]}, {key: "c2", encrypts: null}, {key: "c3", encrypts: ["arn:aws:kms:r:1:key/k1"]}])
    | check("the scan names the clusters of a key"; map(.used_by) == [["c1", "c3"], []])),
  (aws_items($table; {account: "1", arn: "arn:aws:iam::1:user/u"}; [{ResourceARN: "arn:aws:kms:r:1:key/k1", Tags: []}]; []; [];
      [{key: "arn:aws:kms:r:1:key/k1"}, {key: "cluster-a", encrypts: ["arn:aws:kms:r:1:key/k1"]}, {key: "c2", encrypts: ["arn:aws:kms:r:1:alias/k"]}])[0].used_by as $by
    | check("a cluster that names its key by an alias keeps every key"; $by == ["cluster-a", "a key by another name"] and ids([key("k1"; $by), cluster("a")]) == [["cluster-a"], ["k1"]]));

def failed_options:
  def bad($name; f; $want): ([try f catch .]) as $got | check("options: \($name)"; $got | length == 1 and (.[0] | type) == "string" and (.[0] | contains($want)));
  check("options"; options("dedicated"; "111122223333, 444455556666 "; "2"; "60"; "111122223333"; now + 0.5)
    == {now: now, account: "111122223333", scope: "dedicated", allowed_accounts: ["111122223333", "444455556666"], max_runs: 2, max_resources: 60}),
  check("no accounts"; options("shared"; ""; "3"; "60"; "1"; now).allowed_accounts == []),
  bad("scope"; options("Dedicated"; ""; "3"; "60"; "1"; now); "SCOPE"),
  bad("a line break after a maximum"; options("shared"; ""; "3\n"; "60"; "1"; now); "MAX_RUNS"),
  bad("a line break after the other maximum"; options("shared"; ""; "3"; "60\n"; "1"; now); "MAX_RESOURCES"),
  bad("a line break after an account"; options("shared"; "111122223333\n"; "3"; "60"; "1"; now); "ALLOWED_ACCOUNTS"),
  bad("maximum"; options("shared"; ""; "all"; "60"; "1"; now); "MAX_RUNS"),
  bad("maximum of resources"; options("shared"; ""; "3"; ""; "1"; now); "MAX_RESOURCES"),
  bad("accounts"; options("shared"; "*"; "3"; "60"; "1"; now); "ALLOWED_ACCOUNTS");

def failed_scan($table):
  def t($arn): {ResourceARN: $arn, Tags: [{Key: "managed-by", Value: managed_by}]};
  "arn:aws:ec2:us-east-1:111122223333:" as $ec2 | "arn:aws:kms:us-east-1:111122223333:key/" as $kms
  | (aws_items($table; {account: "111122223333", arn: "arn:aws:sts::111122223333:assumed-role/r/s"};
      [t($ec2 + "volume/vol-gone"), t($ec2 + "security-group/sg-gone"), t($ec2 + "vpc/vpc-1"), t($kms + "k1"), t($kms + "k2"),
       t("arn:aws:iam::111122223333:role/r"), {ResourceARN: "arn:aws:ecr:us-east-1:111122223333:repository/apps", Tags: null},
       t("arn:aws:eks:us-east-1:111122223333:nodegroup/c/n/uuid"), t("arn:aws:eks:us-east-1:111122223333:nodegroup/c/gone/id-gone"),
       t("arn:aws:iam::111122223333:role/r-gone"), t("arn:aws:iam::111122223333:oidc-provider/oidc-gone"),
       t("arn:aws:elasticloadbalancing:us-east-1:111122223333:targetgroup/gone/1"),
       t("arn:aws:elasticloadbalancing:us-east-1:111122223333:loadbalancer/net/l/1"),
       t("arn:aws:elasticloadbalancing:us-east-1:111122223333:listener/net/l/1/2")];
      [{region: "us-east-1", tags: [(["volume", "vol-1"], ["instance", "i-1"], ["instance", "i-dead"], ["vpc", "vpc-1"],
          ["vpc-endpoint", "vpce-1"], ["security-group-rule", "sgr-1"], ["network-interface", "eni-1"], ["natgateway", "nat-1"])
        | {ResourceType: .[0], ResourceId: .[1]} + ({Key: "managed-by", Value: managed_by}, {Key: "tenant", Value: "t"})]},
       {region: "eu-west-1", tags: []}];
      [{arn: "arn:aws:iam::111122223333:role/r", created: "2026-12-15T10:38:12+00:00", tags: []}];
      [{key: "vol-1", created: "2026-12-15T09:44:35.420000+00:00"}, {key: "i-1", created: null, state: "running"},
       {key: "i-dead", created: "2026-12-15T09:44:35Z", state: "terminated"}, {key: ($kms + "k1"), created: "2026-12-15T09:44:35Z", state: "Enabled"},
       {key: "arn:aws:eks:us-east-1:111122223333:nodegroup/c/n/uuid", created: "2026-12-15T09:44:35Z"},
       {key: ($kms + "k2"), created: "2026-12-15T09:44:35Z", state: "PendingDeletion"},
       {key: "arn:aws:elasticloadbalancing:us-east-1:111122223333:loadbalancer/net/l/1", created: "2026-12-15T11:44:35+02:00", state: "active"}])
     | (map(select(.id | contains("gone")).id) | if . == [] then empty else error("still listed: \(.)") end), .
     | map({(.id | split("/") | if .[0] | test("nodegroup|listener|loadbalancer") then .[0] | split(":") | last else last end): .}) | add) as $i
  | check("types"; ($i | map_values(.type)) == {"vol-1": "aws_ebs_volume", "i-1": "aws_instance", "vpc-1": "aws_vpc", "vpce-1": "aws_vpc_endpoint", apps: "aws_ecr_repository",
      "sgr-1": "aws_vpc_security_group_ingress_rule", "eni-1": "aws_network_interface", "nat-1": "unknown", k1: "aws_kms_key", k2: "aws_kms_key", r: "aws_iam_role",
      nodegroup: "aws_eks_node_group", loadbalancer: "aws_lb", listener: "aws_lb_listener"}),
    check("EC2 resources come with all their tags and their ARN"; $i["vpc-1"].tags == {"managed-by": managed_by, tenant: "t"}
      and $i["vpc-1"].id == $ec2 + "vpc/vpc-1" and $i["vpc-1"].region == "us-east-1"),
    check("a time in another form stops the scan"; [try ("2026-12-15 10:38:12" | epoch) catch .] == ["unknown time format: \"2026-12-15 10:38:12\""]),
    check("a time with a line break stops the scan"; [try ("2026-12-15T10:38:12Z\n" | epoch) catch "stop"] == ["stop"]),
    check("creation time"; [$i["vol-1", "loadbalancer", "k1"].created] | unique == [("2026-12-15T09:44:35Z" | fromdateiso8601)]),
    check("a key in its deletion window is pending"; $i.k2.state == "pending" and $i.k1.state == "alive"),
    check("a VPC has no creation time, a role keeps its own"; $i["vpc-1"].created == null and $i.r.created != null);

def failed_tag_checks:
  def now_is(f): tags("a"; 5) | f | to_entries | map({Key: .key, Value: .value});
  def changed(f): [tags_changed(tags("a"; 5); now_is(f))];
  check("the same tags"; changed(.Name = "x") == []),
  (run_keys + ["managed-by", "tenant", "stage", "environment"] | .[] as $key
    | check("\($key) has another value"; changed(.[$key] = "other") | length == 1),
      check("\($key) is gone"; changed(del(.[$key])) | length == 1)),
  check("a changed tag is printed in one line"; changed(.tenant = "t\nx\u001b[2K") == ["tenant is \"t?x?[2K\", the plan has t"]),
  check("a new run tag"; changed(.["qcm-x"] = "1") | length == 1),
  check("no tags at all"; [tags_changed(tags("a"; 5); [])] | length == 8),
  check("a tag that the plan does not have either"; [tags_changed(tags("a"; 5) | del(.tenant); now_is(del(.tenant)))] | length == 1);

def failed_regions($table):
  def id($run): [{Key: "qcm-run-id", Value: $run}, {Key: "Name", Value: "n"}];
  check("runs of other regions, without IAM";
    runs_elsewhere([{ResourceARN: "arn:aws:eks:eu-west-1:1:cluster/c", Tags: id("a")}, {ResourceARN: "arn:aws:iam::1:oidc-provider/x", Tags: id("b")}];
      [{region: "eu-west-2", tags: [id("c")[], id("c")[]]}, {region: "eu-west-3", tags: []}])
    == [{region: "eu-west-1", run_id: "a"}, {region: "eu-west-2", run_id: "c"}]),
  check("the ARN has the partition of the caller"; [aws_items($table; {account: "1", arn: "arn:aws-cn:iam::1:user/u"}; [];
    [{region: "cn-north-1", tags: [{ResourceType: "vpc", ResourceId: "vpc-1", Key: "a", Value: "b"}]}]; []; [])[].id] == ["arn:aws-cn:ec2:cn-north-1:1:vpc/vpc-1"]);

def failed_table:
  def bad($t; $want): check("the table check reports: \($want)"; [$t | table_problems(["aws_vpc", "aws_subnet"])] == [$want]);
  {type: "aws_vpc", action: "delete", arn: "x"} as $v | {type: "aws_subnet", action: "delete", arn: "x"} as $s
  | check("a good table has no problems"; [[$v, $s] | table_problems(["aws_vpc", "aws_subnet"])] == []),
    bad([$v]; "aws_subnet: declared in a module, not in the table"),
    bad([$v, $s, $s]; "aws_subnet: listed twice"),
    bad([$v, $s, {type: "aws_x", action: "report", note: "n"}]; "aws_x: in the table, declared in no module"),
    check("a type that AWS creates by itself is in no module"; [[$v, $s, {type: "aws_x", action: "covered", by: "aws_vpc", implicit: true}] | table_problems(["aws_vpc", "aws_subnet"])] == []),
    bad([$v, {type: "aws_subnet", action: "keep"}]; "aws_subnet: unknown action keep"),
    bad([$v, {type: "aws_subnet", action: "delete"}]; "aws_subnet: delete needs arn, the scan cannot find it"),
    bad([$v, {type: "aws_subnet", action: "report"}]; "aws_subnet: report without arn needs a note"),
    bad([$v, {type: "aws_subnet", action: "covered", by: "aws_y"}]; "aws_subnet: covered by aws_y, which is neither delete nor report");

[failed_table, failed_decisions($table[0]), failed_details($table[0]), failed_keys($table[0]), failed_scan($table[0]), failed_options, failed_tag_checks,
  failed_regions($table[0])]
| if . == [] then empty else "\(join("\n"))\n" | halt_error(1) end
