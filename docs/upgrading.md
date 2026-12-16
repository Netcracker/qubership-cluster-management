# Upgrading an existing checkout or stack

Each section describes one change and what to do on a checkout or stack that predates it. All of these changes came
after release `2026.11.16`; the newest change comes first.

## Keys of `cost_tags` that start with `qcm-` are refused

They are reserved for the [run tags of temporary environments](deployment.md#run-tags-of-temporary-environments). A
stack that has such a key in `cost_tags` fails its next plan: rename the key.

## EBS volumes of claims get the cost-allocation tags

The `aws-ebs-csi-driver` add-on now receives the cost-allocation tags as `controller.extraVolumeTags`. The next apply
of `aws/kubernetes` updates the add-on in place, which restarts the CSI controller. New volumes carry the tags;
volumes that exist keep theirs. A `LoadBalancer` Service of the entry on AWS gets the tags of its load balancer as an
annotation; whether a load balancer that exists is tagged again depends on the controller that made it ([Cost-allocation tags](deployment.md#cost-allocation-tags)).

## Data disks and new inputs of the VM modules

The VM modules gained data disks, an identity, fixed private IPs and root disk settings. Every new input defaults to
what existing VMs have, so the next plan of an existing stack changes nothing; check it with
`task test:upgrade-plan STACK=<stack> COMPONENT=vms` ([Virtual machines](deployment.md#virtual-machines)).
An installed Kubemarine cluster gets data disks only if its stack imports the `-data-disks` fragment, and that move is
a migration, node by node ([Data disks](vm-installation.md#data-disks)).

## Azure VMs take their backup policy from the backup component

`catalog/kubemarine/azure-vms` reads the backup policies from the state of the `backup` component. A Kubemarine stack
on Azure therefore imports `catalog/azure/backup`; its workflows apply `backup` before the VM groups
([Backup](deployment.md#backup)).

## EKS access entries replace the kubectl IAM user

The IAM user `<environment>-kubectl` with static keys now exists only in the local lab: a real AWS stack loses it on
the next apply. Before that apply, add the operator and runner roles to `access_entries`; operators then sign in with
their role. A cluster created before access entries runs in `CONFIG_MAP` mode and needs two applies, through
`API_AND_CONFIG_MAP` ([AWS EKS access](deployment.md#aws-eks-access)).

## Cost-allocation tags replace the old tags

Cloud resources carry new cost-allocation tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) instead of
`Environment` and `ManagedBy = "terraform"` (GCP: `managed_by`). The next apply retags existing resources in place.
Update cost reports, budgets and policies that select on the old tags or on the value `terraform`
([cost-allocation tags](deployment.md#cost-allocation-tags) maps the old keys to the new ones).

## The Kubernetes API is closed by default

`aws/kubernetes` has no public endpoint unless `public_access_cidrs` lists CIDRs, and `azure/kubernetes` requires
`api_server_authorized_ip_ranges`. An existing stack that other machines reach must set them before the next apply,
or that apply removes the public EKS endpoint ([API access and HTTPS](deployment.md#kubernetes-api-access-and-https)).

## Encrypted root volumes recreate the Nexus and VM instances

The next apply recreates the existing Nexus and Kubernetes VM instances (`aws/nexus`, `aws/vms`): the encrypted root
volume (`root_block_device.encrypted`) cannot be changed in place. Data on the root volume is lost, and the instance
ID and public IP change. Back up first.

Checked against the AWS provider pinned in the lock files (6.70 for `aws/nexus`, 6.71 for `aws/vms`): `encrypted` in
`aws_instance.root_block_device` is ForceNew. On an account that already has these instances, `tofu plan` shows the
recreation and three in-place changes of the same hardening:

| Resource | Change | Effect |
|---|---|---|
| `aws_instance` in `aws/nexus` and `aws/vms` | **Recreated** (`encrypted = true`) | Root volume data is lost; instance ID and IP change. `aws/nexus` is also recreated by any change of `user-data.sh.tftpl` (`user_data_replace_on_change`), so one apply recreates it only once |
| `aws_eks_cluster` encryption (`encryption_config`, KMS key) | In place | Secrets encryption is added to the running cluster. It cannot be removed afterwards |
| `metadata_options` (IMDSv2) on the instances | In place | Applies on the instance that is recreated anyway |
| `vpc_config`: `endpoint_private_access`, `public_access_cidrs` | In place | The empty default closes the public endpoint: see [API access](deployment.md#kubernetes-api-access-and-https) |

Before the apply:

- Nexus: back up the blob store and the database (`/opt/sonatype-work/nexus3`) with Nexus' own backup task, or copy the
  directory off the instance, and restore it on the new one. If the blob store sits on the root volume, it is lost
  otherwise.
- VMs and anything else on a root volume: either accept the recreation, or keep the instance: stop it, snapshot the
  root volume, copy the snapshot with encryption on, register an AMI from the copy and recreate from that AMI (the
  instance is still recreated, but with its data).
- Run `tofu plan` and check that only the listed resources are replaced. Do not apply on a stack whose Nexus holds the
  only copy of artifacts.

## OpenTofu replaces Terraform

The tools image no longer has a `terraform` binary. The lock files now point to `registry.opentofu.org`, so re-run
`tofu init` (or the next `atmos terraform` command) in every component with an old `.terraform/` directory.

Existing state in `terraform.tfstate.d/` works as is: OpenTofu reads state written by Terraform 1.16.5 and rewrites it
on the next apply; the state then names providers by their `registry.opentofu.org` addresses. Going back to the old
Terraform image is not supported: if you must, keep the same provider versions and test a `plan` on a copy of the
state first.

## Task entry points replace the scripts

Run the Task entry point in place of the old script or command:

| Old | New |
|---|---|
| `local/lab.sh start`, `start-azure`, `stop` | `task lab:up`, `task lab:up CLOUD=azure`, `task lab:stop` |
| `local/lab.sh check` | `task test`, `task test:render` |
| `local/lab.sh run <stack> <command>` (run logs) | `task -d local logs:run STACK=<stack> -- <command>`; `task lab:deploy` and `task lab:destroy` collect the run logs too |
| `local/lab.sh secrets-init`, `with-secrets`, `tunnel … stop` | `task ops -- secrets:init`, `secrets:exec`, `tunnel:stop` |
| `bundle/build.sh` | `task bundle`, then `task bundle:pack` for a release |
| `Test-Project.ps1` | `task test` |
| `Start-Local.ps1`, `Start-AzureLocal.ps1` | `task lab:up`, `task lab:up CLOUD=azure` |
| `Stop-Local.ps1` | `task lab:stop` |
| `Prepare-Cluster.ps1`, `Prepare-AzureCluster.ps1` | The deploy workflow; by hand `task ops -- prepare STACK=…` or `prepare-azure` |
| `Get-NexusTerraformEndpoint.ps1` | Nothing: the Nexus module finds the port itself |

The PowerShell scripts in `local/scripts` and the Docker CLI in the tools image are gone: run everything through
`devbox shell` and Task.

The same change moved two settings. The lab stacks no longer set `HTTPS_PROXY`: export the proxy in the shell, and
Task forwards it to the tools container. The tools container runs as you:
[give back root-owned files](local-development.md#devbox-taskfiles-and-the-tools-container) once.
