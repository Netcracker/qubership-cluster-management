# Deploy to real cloud accounts

This guide covers real AWS, Azure and Google Cloud accounts: credentials, AWS EKS access, the per-cloud settings,
virtual machines, backup, registries, Kubernetes API access and cost-allocation tags. For the Floci labs, see
[First run with Floci](getting-started.md). For Kubernetes installed on VMs, see
[Kubemarine installation](vm-installation.md).

The real-cloud templates are inactive until configured and enabled. Providers read their
credentials from environment variables (below). Real-cloud deployment has not been verified.

The tools image has no Azure CLI or gcloud, and a login on the host (`az login`, `gcloud auth`, `~/.aws`) does not
reach the tools container, which has its own home directory (`.local-runtime/home`). Give the providers credentials
as environment variables instead: add them to the stack secrets (`sops secrets/<stack>.yaml`) and run Atmos under
`task ops -- secrets:exec STACK=<stack> -- atmos …`. AWS: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and, for
temporary credentials, `AWS_SESSION_TOKEN`. Azure: `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`, `ARM_TENANT_ID` (a service
principal). Google Cloud: `GOOGLE_CREDENTIALS` (the service account key JSON). Create the service principal or service
account with the `az` or `gcloud` CLI on any other machine.

## AWS EKS access

The EKS cluster uses access entries (`authentication_mode: API`), not the `aws-auth` ConfigMap. Name the IAM roles
of the operators and the CI runner in the stack; each gets the EKS cluster-admin access policy unless it names another:

```yaml
components:
  terraform:
    kubernetes:
      vars:
        access_entries:
          operators: {principal_arn: arn:aws:iam::<account>:role/<operators-role>}
          runner: {principal_arn: arn:aws:iam::<account>:role/<runner-role>}
```

The IAM user `<environment>-kubectl` with static keys exists only in the local lab (`local_endpoint` set). A real
stack that had it loses it on the next apply; operators sign in with their role (`aws eks update-kubeconfig --name
<environment>-eks --role-arn …`) after it is in `access_entries`.

An existing cluster created before access entries runs in `CONFIG_MAP` mode, and EKS changes the mode one step at a
time: set `authentication_mode: API_AND_CONFIG_MAP` in the stack and apply, check that the access entries work, then
remove the override (back to `API`) and apply again.

## Azure

1. Create a service principal for the intended subscription and put `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET` and
   `ARM_TENANT_ID` in the stack secrets.
2. In the stack you create from `stacks/customers/customer1/azure/staging.yaml.example` (step 4), set
   `ARM_SUBSCRIPTION_ID` under `env:`. It is not a secret.
3. Review region, network ranges, AKS service CIDR, VM size, quotas, and role-assignment permissions.
4. Enable the completed template as a YAML stack. Use a distinct stage if a local stack is already active.

Create .local-runtime before retrieving kubeconfig if the directory does not exist.
AKS uses a separate managed identity with Network Contributor on its subnet.
workflows/azure.yaml contains an infrastructure workflow; its real deployment has not been verified.
Review individual component plans before a combined apply. Kubernetes requires an existing network.

## Google Cloud

1. Create a service account with the needed roles and a key for it; put the key JSON in the stack secrets as
   `GOOGLE_CREDENTIALS`.
2. Set project_id, location, region, and real operator admin_cidrs in the GCP template, replacing the documentation-range CIDR.
3. Review billing, quotas, IAM, API-enablement permissions, and role-assignment permissions.
4. Enable the completed template as a YAML stack. Use a distinct stage if a local stack is already active.

GKE uses a separate node pool and service account. node_count is per zone; the template uses a zonal location.
deletion_protection=true is enabled by default. Network provisioning enables Compute, Container, and IAM APIs
and does not disable them during resource deletion.
workflows/gcp.yaml contains an infrastructure workflow; its real deployment has not been verified.

## Virtual machines

The VM modules [aws/vms](../components/terraform/aws/vms/README.md), [azure/vms](../components/terraform/azure/vms/README.md)
and [gcp/vms](../components/terraform/gcp/vms/README.md) let each VM group set data disks, an identity (instance
profile, managed identity or service account), fixed private IPs and root disk settings. The Kubemarine catalogs use the
data disks for etcd and containerd when the stack imports the `-data-disks` fragment of its cloud (opt-in);
[Data disks](vm-installation.md#data-disks) describes how they are prepared on the nodes.

An identity is optional. If you set one, every pod on the VM can use its permissions through the metadata
service, not only the node's own processes. On AWS, set `metadata_hop_limit` to 1 if pods do not need the
metadata service; on Azure and GCP, give the identity only the roles that every pod on the node may have.

Every new input defaults to what existing VMs have, and the node catalogs declare no data disks, so an upgrade plan of
an existing stack that does not import a fragment changes nothing. `task test:upgrade-plan STACK=<stack> COMPONENT=vms`
checks that the plan deletes, replaces or forgets nothing (creates are allowed; see the
[quality gate](quality-gate.md)). Settings that replace a VM or a disk are listed in each component README.

### Known gaps

- Windows VMs are not supported. The modules expect Linux images with SSH key access, and the disk step supports Linux
  only.
- GCP VMs are not backed up yet. AWS and Azure VMs are covered by [Backup](#backup).
- Azure Ultra Disk and Premium SSD v2 data disks are not supported. They need zonal VMs and other attachment settings.

## Backup

VMs that hold state (Nexus and the Kubemarine node groups, not the jump host) are backed up by the cloud's backup
service. The product catalogs turn it on; a stack opts out per component or group.

- **AWS** (`aws/backup`, `stacks/catalog/aws/backup.yaml`): one vault per stack, encrypted with its own KMS key, and
  the plan `daily` (03:00 UTC, kept 35 days). A VM joins a plan through the tag `backup-plan`, which `aws/nexus` and
  `aws/vms` set from their `backup_plan` var. The var is null in the modules; `catalog/aws/nexus` and the VM groups of
  `catalog/kubemarine/aws-vms` (except the jump host) set `daily`. Set `backup_plan: null` to opt out. A stack that does not apply
  `aws/backup` only carries the tag.
- **Azure** (`azure/backup`, `stacks/catalog/azure/backup.yaml`): one Recovery Services vault and the VM policy
  `daily` (03:00 UTC, 30 daily points). `catalog/kubemarine/azure-vms` gives every VM group the `policies` of that
  state as `backup_policies`, so the stack imports `catalog/azure/backup`, and sets `backup_policy: daily` (the jump
  host: null). Set `backup_policy: null` on a group or in the stack to opt out.
- **Order.** The Kubemarine workflows apply `backup` after the network and destroy it after the VM groups.
- **Deleting a vault.** An AWS vault with recovery points is deleted only with `force_destroy: true`, which deletes
  them too; real stacks keep it false and remove the recovery points on purpose. An optional `vault_lock` is a
  governance-mode lock that can be removed again; a compliance lock is not offered, because it would keep the vault
  forever. On Azure, soft delete is on and cannot be turned off from the stack: destroying the VM groups leaves their
  backup items soft-deleted for 14 days, and the vault cannot be destroyed until they are gone. Wait, or purge them
  (the procedure is in `components/terraform/azure/backup/README.md`); until then a destroy and recreate of the stack
  under the same names is blocked.
- **Restore.** AWS: start a restore job of the recovery point in the vault (console or `aws backup
  start-restore-job`) with the role of the `role_arn` output. Azure: restore the VM or its disks from the protected
  item in the vault. A restored Nexus VM keeps its data; recreate the VM resource of the stack from it with
  `tofu import` or replace the old instance with the restored one.

## Registries and artifact repositories

`aws/ecr`, `azure/acr` and `aws/codeartifact` are optional: their catalogs (`stacks/catalog/aws/ecr.yaml`,
`stacks/catalog/azure/acr.yaml`, `stacks/catalog/aws/codeartifact.yaml`) define no repository, and Nexus with the
offline bundle stays the source of the stack's images and packages. A stack that uses a cloud registry imports the
catalog and lists its repositories. ECR keeps tags immutable and scans on push; ACR gives the AKS kubelet identity
AcrPull; CodeArtifact mirrors public sources through repositories with an external connection.

## Ingress entry

Traffic enters a cluster through one Gateway, `ingress/entry`, installed by the `envoy-gateway` component
(`stacks/catalog/helmfile/envoy-gateway.yaml`): the Gateway API CRDs (standard channel), the Envoy Gateway controller
and the Gateway with its Envoy Service. Importing that catalog also gives Argo CD, Kiali, the MinIO console, Headlamp
and traefik their HTTPRoutes; their Services are ClusterIP. traefik stays the Ingress controller inside the cluster
for the hosts of its route and publishes the address of the entry in the status of each Ingress.

- **Service of the entry.** `entry.service.type` is LoadBalancer by default; a stack behind its own load balancer
  sets NodePort (customer1 AWS and Azure do). The node ports are fixed: 30086 (HTTP) and 30087 (HTTPS, only with
  `entry.tlsSecret`).
- **istio gateway instead of Envoy.** Import `catalog/helmfile/entry-istio` after the envoy-gateway and istio
  catalogs: istiod runs the gateway as `ingress/entry-istio`, the routes are the same. Set the `entry_service` var of
  `aws/load-balancer` to that name, and give the load balancer a health check on a route: the istio gateway has no
  `/healthz` of its own.
- **Order.** Install `envoy-gateway` before istio and the applications, and remove it after them.
- **TLS.** Unchanged: the AWS ALB terminates TLS with `certificate_arn`. An HTTPS listener on the Gateway needs a
  `kubernetes.io/tls` Secret in the `ingress` namespace (`entry.tlsSecret`); cert-manager is not part of the stack.
- **Kubemarine stacks.** Not covered by the lab: import the envoy-gateway catalog with `entry.service.type: NodePort`
  and point the haproxy/keepalived balancer of the cluster at node port 30086.

### Moving an existing AWS stack to the entry

`aws/load-balancer` forwards every host to the entry: one target group on the entry node port replaces the target
groups, host rules and security-group egress rules of the four consoles.

1. Remove `headlamp_node_port` from the stack: the variable is gone.
2. Deploy `envoy-gateway` and the applications again, so the HTTPRoutes exist and the console Services become
   ClusterIP.
3. Apply `load-balancer`. The plan replaces the target groups, listener rules and egress rules and updates the
   listeners in place; the ALB, its security group and its DNS name stay. The consoles answer again once the apply
   completes.
4. Anything that used the console node ports 30080–30083 now goes through the entry (node port 30086 or the ALB).

## Load balancers

Import load-balancer catalogs explicitly once backends are known.
Azure requires resource_group_name/vpc_id from network, backend_addresses (name to private IP), and frontend/backend ports.
GCP requires backend_instances (VM self-links), port_range, and HTTP health-check settings.
Configure client/health-check firewall access for GCP and NSG/backend-port access for Azure.
These components do not configure AKS/GKE ingress: point them at the node port of the entry (30086), as the Azure
lab stack does.

Helmfile templates retain laboratory settings, including anonymous Kiali access and Argo CD server.insecure.
Agree on TLS, authentication, storage classes, and persistence before exposing them externally.

## Kubernetes API access and HTTPS

| Variable | Module | Default | Effect |
|---|---|---|---|
| `public_access_cidrs` | `aws/kubernetes` | `[]` | CIDRs that may reach the public EKS endpoint. Empty: no public endpoint, the API is reachable from inside the VPC only |
| `api_server_authorized_ip_ranges` | `azure/kubernetes` | none (required) | CIDRs that may reach the AKS API server. At least one, so an open API is a decision of the stack |
| `certificate_arn` | `aws/load-balancer` | `null` | ACM certificate: HTTPS listener on 443 with the `ELBSecurityPolicy-TLS13-1-2-2021-06` policy, HTTP redirects to it. Null: plain HTTP on 80 |

A real stack lists its operator and CI runner CIDRs, for example in the component's `vars`. The Floci lab stacks
(`customer1`, `customer2`) set `0.0.0.0/0`, because the lab and the runners reach the API from outside the network;
that value in a module's `trivy.tfvars` fails the [quality gate](quality-gate.md) (AWS-0040, AWS-0041).

## Cost-allocation tags

The cloud resources of a stack carry the same tags (labels on GCP):

| Tag | Value |
|---|---|
| `tenant`, `stage`, `environment`, `cloud` | Atmos stack vars |
| `managed-by` | `qubership-cluster-management` |

Extra tags come from the `cost_tags` var. Set it in the `terraform` section of a stack, for example in a customer's
`_defaults.yaml`, so that it reaches the OpenTofu components only, not the Helmfile ones:

```yaml
terraform:
  vars:
    cost_tags:
      cost-center: cc-1234
      owner: platform-team
```

Only the cloud modules (`components/terraform/aws|azure|gcp/*`) declare it. `kubernetes/*` and `kubemarine` create
in-cluster objects, not cloud resources, so they are not tagged; OpenTofu warns about the undeclared value there and
ignores it. On AWS the cluster itself creates the load balancer of the entry Service (type `LoadBalancer`), so a stack
that uses one sets the same `cost_tags` in `components.helmfile.envoy-gateway.vars` too.

**Replaced tags.** Before these tags the modules set `Environment` and `ManagedBy = "terraform"` (AWS, Azure VMs) and
the labels `environment` and `managed_by = "terraform"` (GCP VMs). They are gone: the next apply of an existing stack
retags its resources in place (`Environment` becomes `environment`, `ManagedBy`/`managed_by` becomes `managed-by` with
the value `qubership-cluster-management`). Cost reports, budgets and policies that select on the old keys or on
`terraform` must switch to the new ones ([Upgrading](upgrading.md#cost-allocation-tags-replace-the-old-tags)).
`Name` and `Role` stay.

The mandatory tags win over extra keys of the same name. Keys and values follow the GCP label rules (lowercase
letters, digits, `_` and `-`, up to 63 characters), so a stack tags the same way on every cloud; mandatory values are
lowercased and other characters replaced with `-`. Each cloud module has the same `cost_tags.tf` (`task lint:copies`
checks it); copies, not a symlink, because a Windows checkout without `core.symlinks` turns a symlink into a text file.

| Cloud | How | Not tagged |
|---|---|---|
| AWS | Provider `default_tags`; the EC2 root volumes explicitly (`root_block_device.tags`); the EBS volumes of PersistentVolumeClaims through `controller.extraVolumeTags` of the `aws-ebs-csi-driver` add-on; the load balancer of the entry Service through its `aws-load-balancer-additional-resource-tags` annotation | Volumes of claims that existed before the add-on had the tags; volumes of a CSI driver that the stack does not manage (`enabled: false`); load balancers of other `LoadBalancer` Services |
| GCP | Provider `default_labels`; the GKE node VMs and disks through `node_config.resource_labels` (updated in place); the VM boot disks through `boot_disk.initialize_params.labels` | Boot disks of VMs that existed before the labels: `initialize_params` is ForceNew, so the labels are ignored on existing VMs (`ignore_changes`) instead of recreating them. Disks of PersistentVolumeClaims and load balancers of Services: the cluster creates them, and the component sets labels only on the cluster and its nodes |
| Azure | `tags` on each taggable resource; the AKS node pool (`default_node_pool.tags`: the scale set and its instances); the cluster tags reach the node resource group and the resources AKS creates there (load balancer, public IPs, NSG, route table, identities) | OS disks of the VMs (`os_disk` has no tags, and VM tags are not copied to the disk) and of the AKS nodes; disks of PersistentVolumeClaims, on which the component sets no tags. Cover them with Azure Cost Management tag inheritance (subscription or resource group tags applied to the cost records) |

### Run tags of temporary environments

An environment that lives for one test run or one working day carries four more tags. They say which run owns a
resource and when it may be removed:

| Tag | Value |
|---|---|
| `qcm-run-id` | Id of the run, unique per environment: lowercase letters, digits, `_` and `-`, up to 63 |
| `qcm-owner` | Who started it: a login in the same format, or `nightly` |
| `qcm-flow` | `nightly` or `dev` |
| `qcm-expires-at` | End of life, UTC epoch seconds |

Pass them in the environment as one JSON object, the same for every command of the run:

```bash
export TF_VAR_run_tags='{"qcm-run-id":"dev-1234","qcm-owner":"jdoe","qcm-flow":"dev","qcm-expires-at":"1797329400"}'
```

- All four or none. A plan with a part of them, another key or a malformed value fails.
- They belong to temporary environments only, so they are never set in a stack file, and `cost_tags` refuses keys that
  start with `qcm-`. Unset `TF_VAR_run_tags` before you work on a permanent stack: an apply with it marks that stack
  as temporary, and nothing refuses it. Unset means unset or `{}`; an empty value fails.
- They are fixed for the life of the environment. The state of each OpenTofu component keeps the values of its first
  apply, and a later plan with other values fails before it changes anything. To keep an environment longer, set a
  later expiry when you create it. `destroy` works with any valid values, or with none.
- A later apply **without** the variable is not refused: it removes the tags, replaces the nodes of EKS node groups
  (their launch template changes), and the next apply may then set other values. Keep the variable set until the
  environment is destroyed.
- Helmfile has no such check. `envoy-gateway` writes the values of the current shell to the load balancer, so apply it
  with the same variable as the rest. In a workflow that runs the OpenTofu components first, they stop other values.

### Report of expired environments (AWS)

`task cloud:sweep:plan` lists the environments of an AWS account whose run tags have expired. It only reads;
[`task cloud:sweep:apply`](#removal-of-expired-environments-aws) deletes.
For Azure and GCP there is [only the report](#report-for-azure-and-gcp).

```bash
task cloud:sweep:plan REGIONS='eu-west-1 eu-central-1' SCOPE=dedicated ALLOWED_ACCOUNTS=111122223333
```

| Variable | Default | Meaning |
|---|---|---|
| `REGIONS` | `AWS_REGION`, else `AWS_DEFAULT_REGION` | Every region in which temporary environments run, separated by spaces. A run that exists only in a region that is not listed shows up by its IAM roles alone |
| `SCOPE` | `shared` | `dedicated`: the account holds temporary environments only. Then a resource of this project without run tags is reported too |
| `ALLOWED_ACCOUNTS` | none | Account ids in which an environment may be marked for deletion |
| `MAX_RUNS` | `3` | With more expired runs than this, doubtful ones included, none is marked for deletion |
| `MAX_RESOURCES` | `40` | A run with more resources to delete than this is not marked for deletion. A full stack with one node has about 30; each node and each volume of a claim adds to it |

The credentials come from the AWS variables of the shell (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
`AWS_SESSION_TOKEN`). `AWS_PROFILE` is not used: when it is set without the keys, the task stops.

The credentials need read access: `tag:GetResources`, `ec2:Describe*`, `elasticloadbalancing:Describe*`,
`eks:List*` and `eks:Describe*`, `kms:ListKeys` and `kms:DescribeKey`, `iam:GetAccountAuthorizationDetails`,
`iam:ListOpenIDConnectProviders` and `iam:GetOpenIDConnectProvider`. `iam:GetAccountAuthorizationDetails` is broad: it
also returns every policy of the account. The task keeps only the names, creation times and tags of users and roles, in
a directory that only its owner can read. Delete `.local-runtime/sweep` when you no longer need the plan.

The task also looks for run tags in every region that is enabled in the account, not only in `REGIONS`. A policy that
denies calls to some regions makes the task fail, so it must let the role of the task read there.

The task prints one line per run, with its stacks and its number of resources, and writes the whole plan to
`.local-runtime/sweep/plan.json`. A run gets one of three decisions:

- `live`: it has not expired, or it expired less than an hour ago.
- `delete`: it has expired and nothing speaks against its removal. The plan lists what would go, in order, and what
  would stay.
- `report`: it has expired, but a person has to look. The output says why:
  - the account is shared or not in `ALLOWED_ACCOUNTS`, or more than `MAX_RUNS` runs have expired;
  - a resource of the same stack (`tenant`, `stage`, `environment`) has no valid run tags or belongs to another run;
  - the run has more than `MAX_RESOURCES` resources to delete, or some in a region that is not in `REGIONS`;
  - the resources of the run belong to several stacks, have no stack tags or some that the modules would not write, or
    differ in expiry, owner or flow;
  - the expiry does not fit the first resource of the run: it is earlier, or later than such a run may live (6 hours
    for `nightly`, 25 hours for `dev`), or no resource has a creation time;
  - a resource is of a type that [taskfiles/sweep-aws.json](../taskfiles/sweep-aws.json) does not list;
  - the run holds only resources that the task never marks for deletion.

The task fails when an environment has expired, when a resource has incomplete run tags or, with `SCOPE=dedicated`, when
a resource of this project has no run tags, so a scheduled job shows it. It also fails when one of its calls fails: a part that could not be read never counts as clean. With `task -x` the exit code
tells the two apart: 2 means that a person has to look. Without `-x` Task has one code for every failure.

To keep an expired environment for a while, change `qcm-expires-at` on one of its resources before the task starts. The
resources of the run then differ in expiry, so the run is only reported. The next deployment of the component that owns
the resource sets the old value again.

Resources that hold data of others (ECR and CodeArtifact repositories, backup vaults) are only reported. So is a KMS key,
unless it encrypts clusters of the run and no other cluster: it may belong to a backup vault or to packages that stay.
No key is deleted while some cluster names its key by an alias, because the task cannot tell which key that is.
The task does not see what else uses the key of a cluster, so do not give that key to image repositories or volumes.
[taskfiles/sweep-aws.json](../taskfiles/sweep-aws.json) lists what the task does with every type.

A resource without any tag is invisible to the task, and so is one outside EC2 and IAM that the tagging API of AWS does
not list. A deleted resource outside EC2 and IAM, such as an add-on or a backup vault, may stay in that list for some
time; a later run of the same stack is then only reported.

An environment whose `envoy-gateway` entry keeps the type `LoadBalancer` is only reported as well: without a controller
of its own the cluster then creates a Classic Load Balancer, a type that the task does not know. Delete the Service of
the entry first, or use `NodePort`.

### Report for Azure and GCP

```bash
AZURE_ACCESS_TOKEN=$(az account get-access-token --query accessToken -o tsv) task cloud:sweep:plan:azure SUBSCRIPTION=11111111-1111-1111-1111-111111111111 SCOPE=dedicated ALLOWED_ACCOUNTS=11111111-1111-1111-1111-111111111111
GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token) task cloud:sweep:plan:gcp PROJECT=my-project SCOPE=dedicated ALLOWED_ACCOUNTS=my-project
```

Both only read, and no task deletes in these clouds. `delete` in the output, the plan and the type tables is therefore
only what the report decides. The decisions, `SCOPE`, `MAX_RUNS`, `MAX_RESOURCES` and the exit status are those of the
report for AWS. A resource whose tags change during the scan stops it: start it again. On Azure `MAX_RESOURCES` counts
resource groups, not what is in them. The plan files are `.local-runtime/sweep-azure/plan.json` and
`.local-runtime/sweep-gcp/plan.json`; delete the two directories when you no longer need the plans.

`ALLOWED_ACCOUNTS` lists subscription ids (a GUID in lower case) or project ids. All
regions are read. The token needs the role Reader on the subscription, or `roles/compute.viewer` and
`roles/container.clusterViewer` on the project. It is passed to the tools container as an environment variable and to
`curl` as input, never as an argument.

Azure:

- The plan lists resource groups, because a group is deleted with everything in it. The group that AKS makes for the nodes
  goes with its cluster.
- The tags of every resource in a group are checked like those of a resource on AWS. A run is also only reported when its
  group, or the group of its nodes, holds a resource of another run, a container registry or a Recovery Services vault,
  when a lock applies to one of these groups, to something in it or to the whole subscription, or when the group of the nodes
  does not have the run tags of the cluster.
- A resource without run tags, stack tags or `managed-by` counts as one of another run, except in the group of the nodes
  and when it is a part of another resource, such as an extension of a VM. The OS disks of VMs have no tags (see
  [Cost-allocation tags](#cost-allocation-tags)), so a run with VMs of the `azure/vms` component is only reported.
- A resource of a run in a group that is not of this run is listed as one that stays.

GCP:

- The scan reads VMs, disks, addresses, forwarding rules and GKE clusters. It asks only for their names, labels, times
  and states, so startup scripts, SSH keys and cluster certificates are never fetched.
- Networks, firewall rules, target pools, health checks, service accounts and role bindings cannot carry labels, so the
  report does not show them: look for them by the name of the environment.
- The VMs and disks of a node pool go with the cluster; when the run has no cluster, it is only reported.
- The disks of PersistentVolumeClaims do not go with the cluster. They and the load balancers of Services are in the
  report only when they carry the run labels, and the `gcp/kubernetes` component does not set them there: look for them by
  hand after a cluster is gone.
- A run with a VM that has deletion protection is only reported. The `deletion_protection` of a cluster exists only in the
  Terraform state, so the report cannot see it.

[taskfiles/sweep-azure.json](../taskfiles/sweep-azure.json) and [taskfiles/sweep-gcp.json](../taskfiles/sweep-gcp.json) list
what the report does with every type.

### Removal of expired environments (AWS)

`task cloud:sweep:apply` makes the same report and then deletes what its plan lists for each run with the decision
`delete`. It is off by default: it ends after the plan unless `SWEEP_APPLY` is the id of the account that the credentials
belong to. No setting skips a rule of the report, so it never deletes in a shared account or in one that
`ALLOWED_ACCOUNTS` does not list. `task lab:destroy` and `atmos terraform destroy` remain the normal way to remove an
environment; this one is for those that were left behind.

Start without the switch and read what would go and what would stay:

```bash
task cloud:sweep:apply REGIONS='eu-west-1 eu-central-1' SCOPE=dedicated ALLOWED_ACCOUNTS=111122223333
```

Then the same with the switch:

```bash
task cloud:sweep:apply REGIONS='eu-west-1 eu-central-1' SCOPE=dedicated ALLOWED_ACCOUNTS=111122223333 SWEEP_APPLY=111122223333
```

- The second start scans the account again and never uses the plan of an earlier one. A run that has expired in between
  is deleted too, although the first report showed it as live.
- `SWEEP_APPLY` also counts when it comes from the environment, so do not export it in a shell or for a whole pipeline.
- Before the first deletion it compares the AWS identity with the one of the scan. Before the first deletion of a run it
  reads the tags of every resource that it is about to delete there again, and once more before each deletion. A tag that
  changed after the scan on one of these resources, such as a later expiry, therefore stops the task with the whole run
  in place.
  A change after the first deletion stops it only when that resource is next; what is gone by then stays gone.
- To stop it, create the file that it names at the start (`touch .local-runtime/sweep-apply.<id>/stop`); it ends before
  the next deletion. A `SIGTERM` to `task` is not enough: Task lets the running command finish. The file stops this start
  only: switch off the schedule as well, or the next one goes on.
- It waits until node groups and clusters are gone before it touches the network and IAM.
- The first difference or failed call stops the whole task, the other runs included. It prints what is left; after the
  cause is gone, a new start continues from a new scan.
- It deletes nothing outside the plan. Network interfaces that keep a security group or a subnet in use for more than
  10 minutes are listed, and the task stops.
- A KMS key cannot be used from the moment its deletion is scheduled. It gets the longest waiting period, 30 days; until
  then `aws kms cancel-key-deletion` and then `aws kms enable-key` bring it back, without its alias. Right before, the
  task looks at the keys of all clusters again and stops when one uses this key. Everything else is gone at once, the
  data on the volumes included.
- Repositories, backup vaults, backup plans and their KMS keys stay. So does the key of a cluster that an earlier,
  interrupted start deleted. The task then ends with an error, even when everything else is gone; `report` in its
  `plan.json` lists them. Delete them by hand: until then their run counts as expired, also for `MAX_RUNS`, and later
  runs of the same stack are only reported.
- Each start keeps its scan and plan in `.local-runtime/sweep-apply.<id>/`. It lists the users and roles of the account;
  delete it when the task has ended and you have dealt with what it left.
- The Terraform state of the environment stays. Delete it before the same stack is deployed again.

Use a separate role for this task and leave the report its read-only one. Besides the permissions of the report the role
needs the calls below; limit those that support it with conditions on both `aws:ResourceTag/managed-by` and
`aws:ResourceTag/qcm-run-id`.

Whoever may write these tags decides what this task deletes. Allow writes of `managed-by` and of the `qcm-*` tags only to
the role that deploys the environments, for example with a condition on `aws:TagKeys` in a service control policy.

- `eks:ListTagsForResource`, `eks:DeleteNodegroup`, `eks:DeleteCluster`
- `ec2:TerminateInstances`, `ec2:RevokeSecurityGroupIngress`, `ec2:RevokeSecurityGroupEgress`,
  `ec2:DetachInternetGateway` and `ec2:Delete*` for `Volume`, `VpcEndpoints`, `SecurityGroup`, `Subnet`, `RouteTable`,
  `InternetGateway`, `Vpc`, `LaunchTemplate` and `KeyPair`
- `elasticloadbalancing:DeleteLoadBalancer`, `elasticloadbalancing:DeleteTargetGroup`
- `iam:ListRoleTags`, `iam:ListAttachedRolePolicies`, `iam:ListRolePolicies`, `iam:DetachRolePolicy`,
  `iam:DeleteRolePolicy`, `iam:DeleteRole`, `iam:ListOpenIDConnectProviderTags`, `iam:DeleteOpenIDConnectProvider`
- `kms:ListResourceTags`, `kms:ListAliases`, `kms:DeleteAlias`, `kms:ScheduleKeyDeletion`

## Existing infrastructure (AWS)

Use this mode when the account owner creates the network, the EKS cluster, IAM roles, KMS keys and security groups.
The components read these resources and create none of them. The example stack is
[staging-existing.yaml](../stacks/customers/customer1/aws/staging-existing.yaml).

| The owner provides | Stack input | Component |
|---|---|---|
| VPC and subnets | `existing_vpc_id`, `existing_subnet_ids` (subnet key to subnet ID) | `network` |
| EKS cluster | `existing_cluster_name` | `kubernetes` |
| IRSA roles, one per key of `irsa_roles` | `irsa_role_arns` (key to role ARN) | `kubernetes` |
| Node IAM role | `node_role_arn` | `kubernetes` |
| Extra security groups of the nodes | `node_security_group_ids` | `kubernetes` |
| KMS key of the node volumes | `kms_key_id` | `kubernetes` |
| Security groups of the VMs and Nexus | `security_group_ids` | `vms`, `nexus` |
| Add-ons installed by the owner | `addons.<name>.enabled: false` | `kubernetes` |

Rules:

- The cluster, its OIDC provider and its secrets encryption stay with the owner.
  The trust policy of every IRSA role names the cluster OIDC provider and the namespace and service account
  from the matching `irsa_roles` entry.
- An IRSA role is never created for an existing cluster unless `create_irsa_roles = true`. With `irsa_enabled`, a
  key of `irsa_roles` without an ARN in `irsa_role_arns` fails the plan. With `irsa_enabled`, the cluster OIDC provider is
  still read, so the identity needs IAM read access and the provider must exist.
- The node role is not created either, unless `create_node_role = true`: with `node_groups`, set `node_role_arn`
  or the plan fails. `irsa_permissions_boundary` sets a permissions boundary on every IAM role the component creates.
- An omitted `kms_key_id` means the AWS managed EBS key (`alias/aws/ebs`).
- `local_endpoint` is for the lab only: it creates a lab IAM user and an admin access entry, also on an existing
  cluster. Real stacks leave it null.
- `access_entries` need a cluster whose authentication mode includes API.
- Set these inputs when the stack is installed. On a stack that created its own VPC or cluster, they plan its
  deletion, and the node inputs replace the launch templates. Check first with
  `task test:upgrade-plan STACK=<stack> COMPONENT=<component> STRICT=true`.
- The plan fails if a stack with `existing_vpc_id` sets `vpc_endpoints`, so do not import
  [private-network.yaml](../stacks/catalog/aws/private-network.yaml) into it. The owner creates the endpoints that
  private nodes need; that fragment lists them.
- Limitation: this mode has no load balancer path yet. Reach the UIs with `kubectl port-forward`.

## Private network profile (AWS)

The defaults stay as they are: subnets are public unless the stack sets `public: false`, the VPC has an Internet
gateway, and the ALB is internet-facing.
A private network is built from three optional catalog fragments imported by the stack:

| Fragment | Effect | The stack also sets |
|---|---|---|
| [private-network.yaml](../stacks/catalog/aws/private-network.yaml) | VPC endpoints for ECR, S3, STS, EC2, load balancing and logs | |
| [private-routing.yaml](../stacks/catalog/aws/private-routing.yaml) | No Internet gateway | `public: false` on every subnet |
| [private-load-balancer.yaml](../stacks/catalog/aws/private-load-balancer.yaml) | Internal ALB | `ingress_cidrs` |

Without the gateway, nodes and VMs have no route to the Internet. Give them egress through the network
of the organization, or use the offline bundle for images and charts.
A private stack leaves `public_access_cidrs` empty, so the EKS API endpoint is private. An internal ALB fails the
plan while `ingress_cidrs` still holds `0.0.0.0/0`.
The example stack is [staging-private.yaml](../stacks/customers/customer1/aws/staging-private.yaml).
