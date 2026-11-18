# Local development

This guide covers the managed Floci lab. See [VM installation](vm-installation.md) for the Kubemarine operator scripts.

## Prerequisites

For a fresh machine, follow [First run with Floci](getting-started.md) first. It includes installation links,
PATH setup, restricted-network provider downloads, proxy/NO_PROXY, and the full first-run sequence for AWS/Azure.
This reference describes the AWS scripts and recovery in more detail.

Run the commands from the repository root in PowerShell 7.
Install Docker Desktop with the Linux engine, Atmos, Terraform, AWS CLI, kubectl, Helm,
Helmfile, and the helm-diff plugin. Internet access is required for packages, Nexus, and charts.
Start Docker Desktop manually before running Start-Local.ps1.

Both customer1 deployment variants were successfully run with Atmos 1.231.1-rc.0.
The new parallel destroy has been tested with command substitutes and dry-run, not through real end-to-end deletion.

## Configuration and stored data

| Path | Purpose |
|---|---|
| `local/compose.yml` | Floci API on 4566, UI on 4500, ALB HTTP entry point on 80 |
| `local/settings.json` | Local endpoint, region, Docker network, subnet/gateway, DNS |
| `local/settings.example.json` | A template for a new machine |
| `stacks/customers/<customer>/aws/_defaults.yaml` | Terraform endpoint, local_lab, HTTPS_PROXY, NO_PROXY |
| `local/floci-data/` | Persisted Floci API data; the bind mount is relative to local/ |
| `.local-runtime/` | Kubeconfig and nodes.json containing node IP and generation |
| `components/terraform/.../terraform.tfstate.d/` | Per-workspace Terraform state |
| Docker volumes | k3s/EC2/registry data stored separately from repository files |

Settings, runtime files, state, and Floci data are excluded from Git. AWS CLI profiles use the user's standard AWS CLI storage.
Removing runtime files does not delete resources. Clearing Floci data while retaining populated Terraform state causes a mismatch.

Create local settings on a new machine without overwriting an existing file:

```powershell
if (-not (Test-Path -LiteralPath ./local/settings.json)) {
    Copy-Item ./local/settings.example.json ./local/settings.json
}
```

Review the proxy address `127.0.0.1:12334` in AWS defaults for your machine.
NO_PROXY must include localhost,127.0.0.1,::1,floci; local scripts extend this list.
Environment changes inside `pwsh -File` affect that process and its children, not the parent terminal.
There is currently no separate terminal-environment initialization script.

## Script entry points

| Script | Parameters and behavior |
|---|---|
| Start-Local.ps1 | No parameters. Checks Docker, creates the external network if absent, starts Floci/UI, waits for Floci health |
| Stop-Local.ps1 | No parameters. Stops Floci/UI and retains data; does not delete customer resources |
| Prepare-Cluster.ps1 | Required -Stack. After Kubernetes creation, fixes node networking/webhook/DNS, configures AWS access/kubeconfig, waits for node/CoreDNS |
| Get-NexusTerraformEndpoint.ps1 | Called automatically by the Terraform external provider for Floci. Reads instance_id from stdin JSON, waits for the Docker-published port, and returns URL JSON. Default timeout: 300 seconds; polling interval: 5 seconds. Does not check application readiness |
| Test-Project.ps1 | Optional -Initialize, -RenderHelmfile, -Stack; validates configuration without apply |
| Local-Lab.psm1 | Internal module used by wrapper scripts; not a standalone executable |

Start does not wait for Argo CD or Nexus. Floci itself may restore persisted resources.
Prepare is called after Kubernetes apply; do not run it before a first deployment.
It requires a local stack with `settings.local_lab: true`.
Test-Project's Initialize flag runs `terraform init -backend=false`; it does not start Docker or the environment.

### Invocation chain

```text
User
├─ Start-Local.ps1 → Local-Lab.psm1: Start-Lab → Docker Compose → Floci + UI
├─ Atmos deploy workflow → Terraform network, Kubernetes
│  └─ access → Prepare-Cluster.ps1 → Prepare-LabCluster
│     ├─ Atmos describe → selected stack configuration
│     ├─ AWS CLI → local Floci EKS/EC2/IAM/STS
│     ├─ Docker → k3s network and node settings
│     └─ AWS CLI + kubectl → profile, kubeconfig, access checks
│  after access succeeds → parallel branches
│     ├─ Terraform Nexus → single apply with provider readiness
│     │  └─ external provider → Get-NexusTerraformEndpoint.ps1 → Docker → URL
│     │     └─ Terraform HTTP provider → Nexus readiness
│     └─ Helmfile → applications → Terraform load-balancer
├─ Atmos destroy workflow → customer resource deletion
└─ Stop-Local.ps1 → Local-Lab.psm1: Stop-Lab → Docker Compose stop
```

Start does not call deploy. Deploy does not start Docker Desktop or Start-Local. Stop does not call destroy.
These are separate user operations with separate results.
The local environment currently covers AWS through `floci/floci`. Compose does not include floci-az or floci-gcp;
the Azure/GCP providers have not yet been configured for those emulators.

### Configuration producers and consumers

| Setting | Consumer | Effect |
|---|---|---|
| settings.json endpoint and region | Local-Lab.psm1 | AWS CLI target during access preparation |
| network, subnet, gateway | Start-Lab / network preparation | External Docker network name and addressing on creation |
| dnsServers | Repair-LabNode | nameserver entries inside the k3s container |
| -Stack customer1-aws-staging | Prepare-Cluster | Stack queried from Atmos |
| vars.environment | Local-Lab and Terraform components | Customer cluster, IAM user, and VM identity |
| vars.local_endpoint and vars.region | Terraform providers | Cloud API target |
| Final stack env.KUBECONFIG | Helmfile launched through Atmos | Cluster access for charts |
| load-balancer.vars.kubeconfig_path | Terraform ALB Kubernetes provider | Access to existing Services |

Local settings and Atmos defaults are separate inputs for separate consumers. Changing one does not update the other;
keep endpoint and region aligned. Stack kubeconfig paths are relative to component directories.
Prepare writes the actual kubeconfig under the repository root's runtime directory.

### Start: actions and result

Start-Local imports [Local-Lab.psm1](../local/scripts/Local-Lab.psm1) and calls Start-Lab.
Before importing the module, it sets `HTTPS_PROXY=http://127.0.0.1:12334`, sets `HTTP_PROXY` to the same
address, and adds `localhost,127.0.0.1,::1,floci` to `NO_PROXY`, preserving existing bypass entries.
To retain these variables for the subsequent Atmos command, run the script directly in the same PowerShell 7
terminal rather than starting a child PowerShell process:

```powershell
& ./local/scripts/Start-Local.ps1
atmos workflow deploy-staging -f customers/customer1/staging-terraform
```

`pwsh -NoProfile -File ./local/scripts/Start-Local.ps1` starts the lab too, but its environment changes do not
propagate back to the calling terminal. The proxy must already be running at the configured address.
These assignments do not persist user or system environment variables or configure Docker Desktop's own proxy.
Initialization checks the Docker CLI/engine, creates .local-runtime, sets local test AWS credentials,
and extends NO_PROXY inside the script process. Start-Lab creates the network if absent,
runs `docker compose up -d`, and waits for Floci health.

The result is an available Floci API and UI. Customer VPC, cluster, Nexus, and applications are created by deployment.
Floci uses the Docker socket to create k3s, EC2, registry, and port-forwarding containers as APIs are called.
Those containers are not separate services in our Compose file.

### Prepare-Cluster: inputs, actions, outputs

Prepare-Cluster imports the module and calls Prepare-LabCluster:

1. Initialize-Lab checks docker/aws/kubectl/atmos, Docker availability, and local API environment settings.
2. Get-LabStack reads the argocd component's configuration through Atmos. Argo CD is only the configuration lookup target;
   an installed Argo CD server is not required for this lookup.
3. environment=customer1-staging determines cluster customer1-staging-eks, container floci-aws-eks-customer1-staging-eks,
   AWS profile floci-customer1-staging, and IAM user customer1-staging-kubectl.
4. Get-LabClusterPlan queries EKS/EC2 for node addressing and compares createdAt with nodes.json to identify cluster generations.
5. Repair-LabNetworks pins the IP, stopping/reconnecting the container when needed. Repair-LabNode fixes the token webhook,
   floci hosts entry and DNS, starts a stopped node, and waits for its Kubernetes API.
6. Set-LabAccess checks the profile identity, creates an access key for the Terraform-created IAM user when necessary,
   and saves credentials/region/endpoint in the AWS CLI profile.
7. It updates kubeconfig with an `aws eks get-token` exec configuration, verifies authentication,
   and waits for Ready nodes and Available CoreDNS.

Prepare changes container configuration and access settings; it is not just a read-only configuration display.
Success means subsequent application steps can access the cluster.

| Output | Subsequent consumer |
|---|---|
| .local-runtime/nodes.json | Future preparation of the same cluster |
| .local-runtime/kubeconfig-customer1-aws-staging.yaml | kubectl, Helmfile, Terraform ALB Kubernetes provider, Kiali CR deletion |
| AWS profile floci-customer1-staging | AWS CLI token generation for kubectl/Helm/Kubernetes provider |
| Fixed node network, hosts, DNS, webhook | k3s and its applications |

To restore access to an existing cluster manually:

```powershell
pwsh -NoProfile -File ./local/scripts/Prepare-Cluster.ps1 -Stack customer1-aws-staging
```

### Stop and configuration checks

Stop-Local calls Stop-Lab, checks Docker, and stops Floci/UI through Compose.
Success confirms those services stopped, not that customer resources were deleted.
Files and Docker volumes remain; run a successful destroy before stopping the environment.

Test-Project checks stacks, Terraform formatting/module validity, and PowerShell syntax. Flags can be combined:

```powershell
pwsh -NoProfile -File ./local/scripts/Test-Project.ps1 -Initialize -RenderHelmfile -Stack customer1-aws-staging
```

Stack selects the configuration for Helmfile rendering, defaulting to customer1-aws-staging.
Terraform validation still covers all modules. Passing these checks does not verify cloud APIs or application runtime health.

## Running the Floci lab

For the AWS and Azure startup, deployment, access checks, and shutdown commands, use
[First run with Floci](getting-started.md#6-start-and-deploy-aws-customer1).
See [Workflows and readiness](architecture.md#workflows-and-readiness) for the AWS deployment and deletion order.

Customer2 has a separate sequential deployment with Terraform confirmation:

```powershell
atmos workflow deploy-staging -f customers/customer2/aws
```

It excludes Nexus/ALB and currently has no destroy workflow.

## AWS application endpoints

Floci UI: http://127.0.0.1:4500. Configured ALB routes serve http://argocd.localhost,
http://kiali.localhost, http://minio.localhost, and http://headlamp.localhost.
Nexus uses a dynamic host port discovered by Terraform; do not hardcode 30000.
Its writable status endpoint returns 200 when ready. MinIO uses persistence.enabled=false;
data is not expected to survive pod replacement.

## Nexus readiness details

### Terraform-managed readiness

`deploy-staging` in `workflows/customers/customer1/staging-terraform.yaml` is a standalone customer1 AWS deployment scenario, including network, Kubernetes, access preparation, Nexus, applications, and the load balancer:

```powershell
atmos workflow deploy-staging -f customers/customer1/staging-terraform
```

It retains the sequence network -> Kubernetes -> access preparation, followed by parallel Nexus and platform branches.
Its internal `deploy-nexus` and `deploy-platform` branches are defined in the same file.
In `deploy-nexus`, a single Terraform apply creates the VM and enables `nexus_wait_for_ready`.
There is no Atmos readiness hook, endpoint step, workflow retry, or second apply in this branch.
For real AWS, Terraform builds the readiness URL from `aws_instance.nexus.public_ip`, falling back to `private_ip`, on port 8081.
The HTTP data source depends on the VM and its HTTP ingress rule, so on initial creation it is read after those
resources are created, within the same apply. The HTTP provider retries requests and the postcondition requires
HTTP 200. The platform branch continues in parallel. With unchanged dependencies, the HTTP data source may be read
during planning. This is not continuous health monitoring.

For local Floci, `data.external.nexus_endpoint` in `components/terraform/aws/nexus/readiness.tf` runs
`local/scripts/Get-NexusTerraformEndpoint.ps1` after the VM and HTTP ingress rule are created. The external
provider passes the instance ID as JSON on stdin. The script reads Docker's published IPv4 port for
`floci-aws-ec2-fwd-<instance-id>-8081`, waiting up to 300 seconds with a 5-second polling interval, and returns
`{"url":"http://127.0.0.1:<port>/service/rest/v1/status/writable"}` on stdout. It does not install anything,
create containers, call Atmos, or send HTTP requests to Nexus. Failure to resolve the port fails the apply.
The HTTP data source consumes this URL and performs application readiness retries within the same apply.
This local integration requires PowerShell 7, the Docker CLI, and a running Docker Desktop on the Terraform host.
The script is not called for real AWS, when readiness is disabled, or when an explicit readiness URL is supplied.
In AWS, the Terraform runner must be able to reach the VM address. No URL environment variable or manual script
invocation is required. Stack validation and workflow dry-runs do not verify a complete deployment.

The HTTP provider retries failed connections and retryable HTTP errors up to 60 times, with 10-second delays
and a 5-second per-request timeout. The postcondition requires HTTP 200. Waiting does not restart installation
or repair failed user-data. The Nexus catalog enables readiness for direct component apply too; the destroy
workflow explicitly disables it.

Local-Lab stack lookups obtain JSON through `atmos describe ... --file` and remove their temporary files.
CLI diagnostics are not parsed as JSON.
Nexus user-data sets DPkg::Lock::Timeout=180 because Floci may install SSH packages concurrently.
ALB uses the customer1 stack's kubeconfig_path, matching Prepare's output file.

## Validation and recovery

```powershell
pwsh -NoProfile -File ./local/scripts/Test-Project.ps1
atmos workflow deploy-staging -f customers/customer1/staging-terraform --dry-run
atmos workflow destroy-staging -f customers/customer1/staging-terraform --dry-run
atmos workflow destroy-platform -f customers/customer1/staging-terraform --dry-run
```

Parallel-group dry-run does not execute child workflows; inspect them separately.
Initialize downloads providers and RenderHelmfile renders charts; neither applies infrastructure.
Failures leave already-created resources in place. Do not reuse a plan after state changes.
The main deployment regenerates plans. To resume application installation from a known step, for example:

```powershell
atmos workflow deploy-platform -f customers/customer1/staging-terraform --from-step minio
```

For Docker Address already in use, compare `docker network inspect aws-local_default` with nodes.json.
The new ordering pins Kubernetes before Nexus creation, but does not repair an existing collision automatically.
Do not delete state or shared Docker networks to bypass the failure.
For local Floci HTTP 502, check proxy bypass. For slow Nexus startup, inspect
/var/log/nexus-install.log and /opt/sonatype-work/nexus3/log/nexus.log inside its EC2 container.
A Helm release that fails with `context deadline exceeded` while its pod is still pulling an image (a slow first
pull) needs more time, not a fix: raise `helm_timeout` (seconds; default 600, the lab stacks set 1200) in the
stack's top-level `helmfile.vars` section, or per component in `components.helmfile.<name>.vars`, then resume the
workflow from that step with `--from-step`.
A chart download that fails with `Client.Timeout exceeded while awaiting headers` (GitHub release assets sometimes
answer slowly) is retried: a `prepare` hook of each release (`components/helmfile/warm-chart.sh`, shared through
`components/helmfile/warm-chart-hook.yaml`) puts the chart into helm's content cache with up to 5 attempts
(`CHART_WARM_ATTEMPTS`) before helm diff and upgrade, which then read it
from the cache. The cache is per checkout (`.local-runtime/home/.cache/helm/content`), so the first deploy of a new
checkout downloads each chart once. Each attempt and its error are printed after `hook[prepare] logs |` (stdout only;
helmfile drops a hook's stderr). If all attempts fail, the step fails with helm's own error: resume it with
`--from-step`.
