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

## Load balancers

Import load-balancer catalogs explicitly once backends are known.
Azure requires resource_group_name/vpc_id from network, backend_addresses (name to private IP), and frontend/backend ports.
GCP requires backend_instances (VM self-links), port_range, and HTTP health-check settings.
Configure client/health-check firewall access for GCP and NSG/backend-port access for Azure.
These components do not automatically configure AKS/GKE ingress: Kubernetes manages Service LoadBalancer resources separately.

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
ignores it.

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
| AWS | Provider `default_tags`; the EC2 root volumes explicitly (`root_block_device.tags`) | None |
| GCP | Provider `default_labels`; the GKE node VMs and disks through `node_config.resource_labels` (updated in place); the VM boot disks through `boot_disk.initialize_params.labels` | Boot disks of VMs that existed before the labels: `initialize_params` is ForceNew, so the labels are ignored on existing VMs (`ignore_changes`) instead of recreating them |
| Azure | `tags` on each taggable resource; the AKS node pool (`default_node_pool.tags`: the scale set and its instances); the cluster tags reach the node resource group and the resources AKS creates there (load balancer, public IPs, NSG, route table, identities) | OS disks of the VMs (`os_disk` has no tags, and VM tags are not copied to the disk) and of the AKS nodes. Cover them with Azure Cost Management tag inheritance (subscription or resource group tags applied to the cost records) |
