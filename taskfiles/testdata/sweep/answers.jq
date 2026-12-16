# The AWS account of `task test:sweep:apply`, as the answers of aws.sh: the expired run "old" with one resource of each
# type that can be deleted, the live run "new" and a permanent stack.
include "sweep";

def region: "us-east-1";
def account: "111122223333";
def arn($service; $rest): "arn:aws:\($service):\(if $service == "iam" then "" else region end):\(account):\($rest)";
def stack($environment): {"managed-by": managed_by, tenant: "t", stage: "s", environment: $environment};
def run($id; $expires): stack("env-\($id)") + {"qcm-run-id": $id, "qcm-owner": "me", "qcm-flow": "dev", "qcm-expires-at": $expires};
def old: run("old"; "1700000000");
def live: run("new"; "4100000000");
def pairs: to_entries | map({Key: .key, Value: .value});
def created: "2023-11-14T12:00:00+00:00";
def ec2($type; $id; $tags): $tags | pairs[] + {ResourceType: $type, ResourceId: $id};
def tagged($arn; $tags): {ResourceARN: $arn, Tags: ($tags | pairs)};
def node_group: arn("eks"; "nodegroup/c-old/ng/11-22");
def cluster($name): arn("eks"; "cluster/\($name)");
def balancer: arn("elasticloadbalancing"; "loadbalancer/net/lb-old/1a");
def target_group: arn("elasticloadbalancing"; "targetgroup/tg-old/2b");
def key($name): arn("kms"; "key/\($name)");
def provider: arn("iam"; "oidc-provider/oidc-old");
def now_tags: [{tags: (old | pairs)}];
def answer($pattern; $answer): "\($pattern)|\($answer | if type == "string" then . else tojson end)";

# The scan.
answer("*sts get-caller-identity*"; {account: account, arn: arn("iam"; "user/u")}),
answer("*get-account-authorization-details*";
  [{arn: arn("iam"; "role/r-old"), created: created, tags: (old | pairs)}, {arn: arn("iam"; "role/r-prod"), created: created, tags: (stack("prod") | pairs)}]),
answer("*list-open-id-connect-providers*"; provider),
answer("*get-open-id-connect-provider*"; [{created: created, tags: (old | pairs)}]),
answer("*describe-regions*"; "us-east-1 eu-west-1"),
answer("*get-resources --query*"; [tagged(node_group, cluster("c-old"), balancer, target_group, key("k-old", "k-vault", "k-shared"); old), tagged(cluster("c-new"); live), tagged(cluster("c-prod"); stack("prod"))]),
answer("*ec2 describe-tags --query*"; [{region: region, tags: [
  ec2("instance"; "i-node", "i-old"; old), ec2("volume"; "vol-old"; old), ec2("vpc-endpoint"; "vpce-old"; old), ec2("security-group"; "sg-old1", "sg-old2"; old),
  ec2("subnet"; "subnet-old"; old), ec2("route-table"; "rtb-old"; old), ec2("internet-gateway"; "igw-old"; old), ec2("vpc"; "vpc-old"; old),
  ec2("launch-template"; "lt-old"; old), ec2("key-pair"; "key-old"; old), ec2("vpc"; "vpc-new"; live), ec2("vpc"; "vpc-prod"; stack("prod"))]}]),
answer("*ec2 describe-tags --filters*"; []),
answer("*describe-instances --query*"; [{key: "i-node", state: "running"}, {key: "i-old", state: "running"}]),
answer("*describe-volumes --query*"; [{key: "vol-old", created: created}]),
answer("*describe-load-balancers*"; [{key: balancer, created: created}]),
answer("*describe-target-groups*"; [{key: target_group}]),
answer("*list-clusters*"; "c-old c-new c-prod"),
# The keys of the clusters right before a key goes.
(("c-new", "c-prod") as $name | answer("*describe-cluster --name \($name) *not_null(cluster.encryptionConfig,*keyArn*"; key("k-shared"))),
(("c-old", "c-new", "c-prod") as $name | answer("*describe-cluster --name \($name) *encryptionConfig*"; [{key: cluster($name), created: created, encrypts: [key({"c-old": "k-old"}[$name] // "k-shared")]}])),
answer("*list-nodegroups --cluster-name c-old *"; "ng"),
answer("*describe-nodegroup --cluster-name c-old *"; [{key: node_group, created: created}]),
# Only k-old goes: a backup vault that the scan does not see needs k-vault, clusters that stay need k-shared.
answer("*list-keys*"; [key("k-old", "k-vault", "k-shared")]),
(key("k-old", "k-vault", "k-shared") as $key | answer("*describe-key --key-id \($key) *"; [{key: $key, created: created, state: "Enabled"}])),
# Before and after a deletion. The node went with its node group.
answer("*eks list-tags-for-resource*"; [{tags: old}]),
answer("*describe-instances --filters *i-node*"; []),
answer("*describe-security-group-rules*=sg-old1 *==`false`*"; "sgr-in1 sgr-in2"),
answer("*describe-security-group-rules*=sg-old1 *==`true`*"; "sgr-out"),
answer("*describe-security-group-rules*"; ""),
answer("*describe-network-interfaces*"; ""),
answer("*describe-vpc-endpoints*State!=*"; ""),
answer("*describe-internet-gateways --internet-gateway-ids*"; "vpc-old"),
answer("*list-attached-role-policies*"; "arn:aws:iam::aws:policy/P"),
answer("*list-role-policies*"; "inline"),
answer("*list-aliases*"; "alias/k-old"),
answer(("* ec2 describe-* --filters *", "*describe-launch-templates*", "*elbv2 describe-tags*", "*list-role-tags*",
  "*list-open-id-connect-provider-tags*", "*list-resource-tags*"); now_tags)
