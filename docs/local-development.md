# Local development

This guide covers the managed Floci lab. See [VM installation](vm-installation.md) for the Kubemarine operator tasks.

## Prerequisites

For a fresh machine, follow [First run with Floci](getting-started.md) first. It covers Docker and Devbox,
restricted-network provider downloads, proxy/NO_PROXY, and the full first-run sequence for AWS and Azure.
This reference describes the tasks, scripts and recovery in more detail.

Run the commands from the repository root in `devbox shell` on Linux or WSL 2 ([Windows laptop](windows-wsl.md)).
Internet access is required for images, providers, Nexus, and charts.

What was run and on which machine: [verification scope](getting-started.md#verification-scope).

## Docker on another machine

A machine without Docker (a Mac) runs the tasks on a Linux machine it reaches over SSH, for example an OrbStack VM that
sees the checkout at the same path. Nothing is installed on the Mac. Write the connection once in `local/dev.env`
(copy [local/dev.env.example](../local/dev.env.example); the file is ignored by git): developers and AI agents read the
SSH destination there and run `ssh "$QCM_DOCKER_SSH" "cd <checkout path> && devbox run -- task <task>"`. The file is a
reference only, nothing reads it automatically. On Linux and WSL 2 it is not needed.

## Devbox, Taskfiles and the tools container

`devbox shell` brings [Task](https://taskfile.dev) and the other developer tools ([devbox.json](../devbox.json));
[Taskfile.yml](../Taskfile.yml) then starts what it needs:

| Part | Started by | What it is |
|---|---|---|
| Tools container | [compose.yml](../compose.yml) | Container `qcm-tools-<checksum of the checkout path>` of the tools image, one per checkout; runs as the calling user; checkout at the same path, host network |
| Emulator | [local/compose.yml](../local/compose.yml), [local/compose.azure.yml](../local/compose.azure.yml) | Floci, its UI and the lab sidecar |

Every task that uses the tools starts the tools container first: a Dockerfile change rebuilds the image and recreates
the container, an unchanged one is skipped.
The tools image keeps the infrastructure tools and Task, no other developer tools ([Tools image](tools-image.md)).
`task --list` shows every task; `task run -- <command>` runs a tool (`task run -- atmos describe stacks`).
An operator task ([local/Taskfile.yml](../local/Taskfile.yml)) runs as `task ops -- <task>` from `devbox shell` and as
`task -d local <task>` inside `task tools:shell`.

```bash
task lab:up                                   # Floci AWS + tools container; CLOUD=azure for Floci Azure (CA trusted too)
task lab:deploy                               # DEPLOY workflow (deploy-staging) of CUSTOMER/CLOUD
task lab:check                                # pods and Helm releases of STACK, then a request through the entry Gateway
task lab:destroy                              # DESTROY workflow (destroy-staging; destroy-infra when the state has no cluster)
task e2e CUSTOMER=customer2                   # all of the above, what CI runs per matrix entry; without KEEP=true the
                                              # lab it leased is released at the end (a failed run keeps it for diagnostics)
task lab:stop                                 # stop Floci; data and resources are kept
task run -- atmos describe stacks             # any command in the tools container
task ops -- prepare STACK=customer1-aws-staging   # an operator task in the tools container
task lab:diagnostics                          # containers, emulator logs, pods and events after a failed deployment
task image:lab                                # the lab sidecar image; image:all adds the linux/amd64 tools image
task bundle:pack                              # split the offline bundle into release assets in dist/
task lab:env                                  # the lab environment of this checkout: slot, ports, network
task lab:list                                 # all lab environments of this Docker host and their checkouts
task lab:stop-all                             # stop every lab of the host (devbox run lab-stop-all)
task lab:release                              # after lab:destroy: remove this lab, give its slot back
```

A checkout runs one of `e2e`, `lab:deploy`, `lab:destroy` and `lab:release` at a time: a second one stops with the
process number of the first. This matters when the client that started a run is gone (a closed SSH session) while the
task still runs on the Docker host.
The check sees the processes of its own machine only, told apart by host name (`uname -n`, which on macOS can change
with the network): it does not know of a run started from another machine that shares the checkout. It watches the
`task` process, not the commands that process started in containers: those can run on after it is gone.

`STACK` defaults to `<CUSTOMER>-<CLOUD>-staging` and the workflow file to `customers/<CUSTOMER>/<CLOUD>`;
customer1 AWS uses `customers/customer1/staging-terraform`.
Overrides: `IMAGE=` (or `QCM_TOOLS_IMAGE` in the environment) picks another tools image;
`LAB_NET_PREFIX=` (or `QCM_LAB_NET_PREFIX`) sets the first two octets of the slot 0 lab network, default `172.18`
(use another, e.g. `172.28`, when kind or another network already holds it).
Devbox scripts run the common tasks without a shell: `devbox run test`, `devbox run e2e`, `devbox run lab-list`,
`devbox run lab-stop-all`.

The tools container runs as the user who calls `task` (passwd and group entries in `.local-runtime/tools`), with
HOME in `.local-runtime/home`: files in the checkout keep their owner, and AWS CLI profiles, kubeconfig caches and
Helm data survive a recreated container. The Floci Azure CA is trusted through `SSL_CERT_FILE`
(`.local-runtime/ca-bundle.crt`), so no root is needed. Files that a root container wrote into an older checkout
stay root-owned; give them back once before the first task:

```bash
sudo chown -R "$(id -u):$(id -g)" .local-runtime components/terraform
```

## Running the Floci lab

For the AWS and Azure startup, deployment, access checks, and shutdown commands, use
[First run with Floci](getting-started.md#6-start-and-deploy-aws-customer1).
See [Workflows and readiness](architecture.md#workflows-and-readiness) for the AWS deployment and deletion order.

Customer2 has a separate sequential deployment:

```bash
task lab:deploy CUSTOMER=customer2
```

It excludes Nexus/ALB and runs the istio gateway as the entry (`catalog/helmfile/entry-istio`); `task e2e
CUSTOMER=customer2` deploys, checks and destroys it, and `task lab:destroy CUSTOMER=customer2` removes it.

## Lab cheat sheet

What to run, and in which order, when you work with the lab by hand. Run the commands one after another, each as a
command of its own, from the repository root in `devbox shell` (from a Mac:
[Docker on another machine](#docker-on-another-machine)).

`CUSTOMER`, `CLOUD` and `STAGE` select the stack: `STACK` is `<CUSTOMER>-<CLOUD>-<STAGE>`, by default
`customer1-aws-staging`. Pass the same `CUSTOMER` and `CLOUD` to every command of one lab, and `STAGE` to
`lab:deploy`, `lab:check`, `lab:destroy` and `lab:diagnostics`. Each checkout gets one lab environment, a numbered
slot of the Docker host ([Parallel lab environments](#parallel-lab-environments)). `task lab:up` takes it, so a
second lab needs a second checkout.

| I want to | Run |
|---|---|
| Check a change without a lab | `task test` and `task lint`; `task test:render STACK=<stack>` renders the charts of one stack |
| Deploy, check and remove a lab in one command, as CI does | `task e2e`; `KEEP=true` leaves the lab deployed |
| Repeat the three CI deploy jobs | `task e2e`, `task e2e CUSTOMER=customer2`, `task e2e CLOUD=azure` |
| Keep a lab to work on | [One lab, step by step](#one-lab-step-by-step) |
| Check the private stage (no Internet gateway, internal load balancer) | [Private stage](#private-stage) |
| Deploy into infrastructure that already exists | [Existing infrastructure](#existing-infrastructure) |
| Check that new code does not replace what an older commit deployed | [Upgrade plan](#upgrade-plan) |
| Run several labs at once | [Several labs at once](#several-labs-at-once) |
| Find out why a run failed, or clean up after Ctrl-C | [After a failed or interrupted run](#after-a-failed-or-interrupted-run) |
| Install Kubernetes on VMs with Kubemarine | [VM installation](vm-installation.md): operator tasks, not the lab tasks |

The times below were measured on the tested machine, an arm64 Linux VM with about 24 GB of memory, with warm caches
and one or two labs running: somewhat faster than the three parallel runs of
[verification scope](getting-started.md#verification-scope). A first run with empty caches takes much longer.
`task e2e` took about 9 minutes for customer1 AWS, 8 for customer1 Azure and 6 for customer2.

### One lab, step by step

```bash
task lab:up                   # lease the slot, start the emulator and the tools container
task lab:deploy               # deploy the stack
task lab:check                # pods, Helm releases, a request through the entry Gateway
task lab:destroy              # remove what the deployment made
task lab:release              # remove the emulator, give the slot back
```

Add `CLOUD=azure` or `CUSTOMER=customer2` to every command for another stack. Between `lab:check` and `lab:destroy`,
work with `task run -- <command>` and `task ops -- <task>`. To keep the lab for later, run `task lab:stop` instead of
the last two commands: it stops the emulator of this checkout (Floci, its UI and the sidecar) and keeps its data and
the deployed resources, and `task lab:up` starts the emulator again. The k3s nodes and EC2 containers that Floci
started keep running; `task lab:stop-all` stops them too, for every lab of the host, and the next `lab:deploy`
restarts the stopped nodes.

Success: `lab:check` lists running pods and deployed releases and prints
`lab:check:entry: argocd.localhost answers through ingress/entry` (customer2: `ingress/entry-istio`). For customer1
AWS it also prints `lab:check:entry: argocd.localhost through the ALB: HTTP 200`.
Measured: `lab:up` under a minute, `lab:deploy` about 5 to 7 minutes for customer1 AWS and 3 for Azure,
`lab:destroy` about 2 to 3 minutes, `lab:release` under a minute.

### Private stage

This stage exists for customer1 AWS only.

```bash
task lab:up
task lab:deploy STAGE=staging-private
task lab:assert:private
task lab:destroy STAGE=staging-private
task lab:release
```

`lab:assert:private` prints one `lab:assert:` line per check and exits 1 on a miss. Measured: `lab:deploy` about
9 minutes, `lab:destroy` about 1 minute.

### Existing infrastructure

This stage exists for customer1 AWS only. The seed (`task lab:seed:existing`) creates what the customer's IT team
would hand over (VPC, subnets, security groups, IAM roles, KMS key, EKS cluster without node groups) and writes its
values to `.local-runtime/seed-existing.env`. Task reads that file when it starts, so `lab:seed:existing` and
`lab:deploy` must be two commands:

```bash
task lab:up
task lab:seed:existing
task lab:deploy STAGE=staging-existing
task lab:assert:existing
task lab:destroy STAGE=staging-existing
task lab:unseed:existing      # refused while the stack still has resources in its state
task lab:release
```

`lab:assert:existing` exits 1 when the state holds a resource the seed made or an output differs from the seed value.
Measured: `lab:deploy` about 5 minutes; `lab:seed:existing`, `lab:destroy` and `lab:unseed:existing` each under a
minute.

### Upgrade plan

Deploy with the older commit, plan with the newer one, then destroy with the code that deployed:

```bash
git checkout --detach <older commit>
task lab:up
task lab:deploy
git checkout --detach <newer commit>
task test:upgrade-plan COMPONENT=network STRICT=true     # once per component
git checkout --detach <older commit>
task lab:destroy
task lab:release
```

Plan each OpenTofu component of the stack: on AWS `network`, `kubernetes`, `load-balancer` and `nexus`; on Azure
`network`, `kubernetes` and `load-balancer`, with `CLOUD=azure` on every `task` command. Add `STAGE=` for another
stage. What passes and fails: [Quality gate](quality-gate.md).
Each plan took under a minute. On the Azure emulator a strict plan of `kubernetes` wants to replace the cluster even
at the commit that deployed it, because the emulator reads back fewer properties. Before you call a failed plan a
regression, run the same plan at the older commit: if it fails the same way, the emulator causes it, not the change.

### Several labs at once

One checkout per lab, for example a git worktree. `local/settings.json` is not in git: copy it to the new checkout.

```bash
git worktree add --detach ../lab-b     # a second checkout of this repository, no new branch
cp local/settings.json ../lab-b/local/
cd ../lab-b
task lab:up                   # leases the next free slot; waits while the host has no memory for one more lab
task lab:env                  # slot, ports and network of this checkout
task lab:list                 # every lab of the Docker host and its checkout
```

Then continue as in [One lab, step by step](#one-lab-step-by-step). Destroy and release the lab before you remove the
worktree.

### After a failed or interrupted run

A failed `task e2e` keeps the lab. Pass the same `CUSTOMER`, `CLOUD` and `STAGE` as the failed run:

```bash
task lab:diagnostics          # containers, emulator log, pods and events
ls .local-runtime/logs        # one archive per deploy and destroy: <stack>-<time>-<pid>-<ok|failed>.tar.gz
task lab:destroy
task lab:release
```

Ctrl-C stops the command and the log archive is still written; a third Ctrl-C skips it
([Run logs](vm-installation.md#run-logs)). A run whose client is gone (a closed SSH session) can still run on the
Docker host: the next `e2e`, `lab:deploy`, `lab:destroy` or `lab:release` then stops with `task ... is already
running in this checkout: process <pid>`. Wait for it, or `kill <pid>` on the Docker host. OpenTofu and Helm that it
started in the tools container can run on: `docker ps --filter name=qcm-tools-` names the tools containers,
`docker top <name>` shows what runs in one. Destroy only when nothing runs there.

Always run `lab:destroy` before `lab:release`. Release removes the emulator with all its resources but leaves the
OpenTofu state. If the state still holds a cluster, a later `lab:destroy` of that stack, after a new `lab:up`, stops
with "prepare cannot reach it". The resources went with the emulator: remove the state of the stack,
`components/terraform/<cloud>/*/terraform.tfstate.d/<stack>/`, before the next deploy.

A cluster that was created but never became ready is still a cluster in the state: while the emulator runs,
`lab:destroy` takes the same path and stops in prepare or when it removes the services. Nothing is installed in such a
cluster, so destroy it with the rest of the stack directly, which does not ask; the file is the one in
`workflows/customers/` that deployed the stack:

```bash
task run -- atmos workflow destroy-infra -f customers/customer1/staging-terraform
```

To check that nothing is left:

```bash
task lab:release              # a second time: "This checkout holds no lab environment."
task lab:list                 # the checkout is no longer listed
```

In slot N, `docker ps -a`, `docker volume ls` and `docker network ls` with `--filter label=floci_namespace=sN`, and
`docker volume ls -q | grep floci-aws-sN-` (the cluster data volumes carry no label), show nothing. Slot 0 has no
namespace: its VPC networks and EC2 volume store stay for the next lab in slot 0.

### Limits, caches and logs

- Slots: 0 to 9 per Docker host ([Parallel lab environments](#parallel-lab-environments)).
- Memory: `lab:up` admits a lab only when the host has its budget, about 5 GB for customer1 AWS and 2.5 GB for the
  other stacks ([Memory of parallel labs](#memory-of-parallel-labs)).
- Caches: images, Helm charts, OpenTofu providers and the Nexus archive are downloaded once per Docker host and
  survive `lab:release` ([Image cache](#image-cache), [Download caches](#download-caches)).
- Logs: `.local-runtime/logs` in the checkout keeps the archive of every `lab:deploy` and `lab:destroy`
  ([Run logs](vm-installation.md#run-logs)); `task lab:diagnostics` prints to the console; in CI each deploy job
  keeps its archives as the artifact `logs-<stack>-attempt<N>`.
- `task lab:stop-all` stops every lab of the host and keeps their data.

## AWS application endpoints

Slot 0 (other slots: their ports, `task lab:env`): Floci UI `http://127.0.0.1:4500`; the ALB forwards to the entry Gateway, whose
HTTPRoutes serve `http://argocd.localhost`, `http://kiali.localhost`, `http://minio.localhost`, and `http://headlamp.localhost`
(slot N: `:QCM_LAB_ALB_PORT` after the host name).
Nexus uses a dynamic host port discovered by OpenTofu ([Nexus readiness](#nexus-readiness-details)); do not
hardcode 30000.
Its writable status endpoint returns 200 when ready. MinIO uses persistence.enabled=false;
data is not expected to survive pod replacement.

## Parallel lab environments

Every checkout (the main one, a git worktree, a parallel session) gets its own lab environment on the Docker host:
`task lab:up` runs `local/lab-env.sh acquire`, which leases a free numbered slot, or confirms the one the checkout
already has, and writes it to `.local-runtime/lab.env`. Compose reads that file (`--env-file`), and the tools container
gets the values in its environment (it is recreated when the slot changes), so Atmos, OpenTofu and `local/lab.sh`
see them in every task, workflow and `task tools:shell`. `QCM_LAB_*` variables exported in the shell override
`lab.env` for Compose, so keep them unset.
Every task that acts on the lab of the checkout (`lab:stop`, `lab:deploy`, `lab:check`, `lab:destroy`) first runs
`local/lab-env.sh check`, which refuses when `lab.env` names a slot that another checkout holds now; `lab:release`
then only removes the stale file and leaves that checkout's lab alone.
`lab:destroy` acts on the stack of `CUSTOMER` and `CLOUD` (customer1 and aws by default): pass them for any other lab.
A stack without a `destroy-staging` workflow is refused with a message instead of falling back to
customer1. `lab:release` also removes the checkout's `.local-runtime/kubeconfig-*.yaml` and `known_hosts-*`, once no
container of its lab runs, so a later lab does not meet the access files of the released one.

The lease is the slot's Docker network, created with the labels `qcm.lab.slot` and `qcm.lab.owner` (the checkout
path): a network name exists once per Docker host, so creating it is the atomic step.
A checkout keeps its slot for good: its OpenTofu state and Floci data refer to that slot's names.
Floci joins every VPC network it creates, and Docker would then move its default route to the network whose name
sorts first (`floci-aws-vpc-*` before `qcm-lab-N`), cutting the API connections in flight; the lab network attachment
has `gw_priority: 100` against that (hence the Docker and Compose minimums of `task doctor`).
The lab's own ports (AWS API, UI, ALB, Azure API, sidecars) listen on 127.0.0.1 only. The ports Floci publishes for
the containers it starts (EKS and AKS APIs, EC2 SSH and security-group ports) use Docker's default bind address,
all interfaces, and Floci has no setting for it; on a host reachable from other machines, set `"ip": "127.0.0.1"` in
the Docker daemon configuration or firewall those ranges.

| | Slot 0 | Slot N (1 to `QCM_LAB_MAX_SLOT`, default and maximum 9) |
|---|---|---|
| Compose projects | `atmos-local`, `atmos-local-azure` | `qcm-lab-N`, `qcm-lab-N-azure` |
| Lab network | `aws-local_default`, `LAB_NET_PREFIX`.0.0/16 | `qcm-lab-N`, 10.99.N.0/24 |
| Environment names | `customer1-staging`, ... | `customer1-staging-sN`, ... (`QCM_LAB_SUFFIX`) |
| Floci containers and volumes | `floci-aws-...` | `floci-aws-sN-...` (`QCM_LAB_NAMESPACE`) |
| Customer VPCs | 10.40, 10.50, 10.60 (customer1 AWS, customer2 AWS, customer1 Azure) | 10.(40/50/60 + 16·N) |
| AWS API, UI, ALB | 4566, 4500, 80 | B+566, B+500, B+80, with B = 20000 + 1000·N |
| Azure API | 4577 | B+577 |
| Lab sidecars | 4590, 4591 | B+590, B+591 |
| EKS / AKS APIs, EC2 SSH | 6500–6599 / 6600–6699, 2200–2299 | B+600–699 / B+700–799, B+200–299 |
| EC2 security-group ports (Nexus) | 30000–30999 | B+800–999 |

A slot whose subnet is in use is skipped. If a VPN, kind or another network already holds 172.18.0.0/16, `lab:up`
prints "Slot 0 skipped" and leases slot 1 instead; a slot N whose 10.99.N.0/24 is taken is skipped the same way.
To keep slot 0, run the first `task lab:up LAB_NET_PREFIX=172.28`: the network keeps those octets afterwards. Slots N
have no override.

Slot 0 keeps the slot-0 layout (no suffix, no namespace, the documented ports), so the first checkout on a host, CI, and a checkout whose existing lab uses
`aws-local_default` keep their names and URLs. In slot N the ALB routes are `http://argocd.localhost:B+80` and so on;
`task lab:env` prints the ports. The environment name drives the cluster, IAM user and AWS profile names, and in slot
N Floci prefixes every container and volume it starts with the namespace `sN` (`FLOCI_DOCKER_RESOURCE_NAMESPACE`):
`floci-aws-s3-eks-customer1-staging-s3-eks`, `floci-aws-s3-vpc-*`, and the names Floci otherwise uses once per host
(`floci-aws-s3-ec2-volumes`, `floci-aws-s3-ec2-volume-helper`, `floci-aws-s3-ecr-registry` and its `-data` volume).
So no two labs ask Docker for the same name or share a volume. The stacks read the slot
through Go templates (`atmos.yaml` enables them): `environment`, `local_endpoint`, the VPC ranges and the Azure
metadata host.

`task lab:list` shows every lab environment of the host with its running containers and owner (a removed checkout
is marked). `task lab:stop-all` (`devbox run lab-stop-all`) stops all of them, whichever checkout started them:
the Compose services of every lab project and the image cache, then the containers Floci started (k3s nodes, EC2 instances, port forwards,
registries: label `io.floci` or names `floci-*`). Data, volumes and networks stay; `task lab:up` in a checkout starts its lab again and
the deploy's `prepare` restarts stopped nodes. To free a slot, run `task lab:destroy` and then `task lab:release` in
its checkout: it removes the emulator containers, the containers, VPC networks and volumes Floci made for the slot (label `floci_namespace=sN`),
the k3s data volumes of its nodes in both clouds, the ECR registry data also in slot 0, and the network lease. A checkout removed without that leaves its
slot taken; remove its containers and its network by hand (`docker network inspect qcm-lab-N`).

### Memory of parallel labs

Labs on one Docker host share its memory, and a lab reaches its peak only during the deployment, so free memory at
`lab:up` says little. Too many labs at once end in the kernel OOM killer, which kills pods of every lab (on a 16 GB VM
six labs at once did). Two settings keep that from happening:

| | Default | What it does |
|---|---|---|
| Admission (`task lab:up`) | `LAB_MEM_MIB`: 5120 for customer1 AWS (with Nexus), 2560 otherwise | After the lease, `local/lab-env.sh admit` waits until the budgets of the labs that run, plus those leased earlier that still start, plus this one fit the host memory less 8192 MiB (`LAB_MEM_RESERVE_MIB`), and the host has this lab's budget available now |
| Node memory | `QCM_LAB_EKS_MAX_MEMORY_MIB=3072` | Ceiling of each Floci k3s node container; Floci derives the kubelet reservations and eviction threshold from it, so a lab that outgrows it evicts its own pods instead of the kernel killing other labs' |

The lease network carries the lab's budget (label `qcm.lab.mem_mib`), so every checkout sees the budgets of the
others; leases are served in the order they were taken, so parallel `lab:up` calls queue. `LAB_ADMIT_WAIT`
(seconds, default 1800) is how long `lab:up` waits before it fails; `task lab:up LAB_MEM_MIB=0` skips the check.
`LAB_MEM_RESERVE_MIB` (`QCM_LAB_MEM_RESERVE_MIB` for the script, default 8192) is the memory kept out of the labs'
budgets: about 3.3 GB of base for the Docker engine, kernel, image cache and tools containers, plus a 5 GB floor of
free memory at the peak of all labs. On the 32 GB VM that admits 4 customer1 AWS labs and one more, 3 customer1 AWS
and 3 others, or 9 others; `QCM_LAB_MEM_CAPACITY_MIB` sets the lab capacity directly. A stopped lab and a lease that
gave up waiting do not count. A lab that runs from before this check counts 5120 MiB. Swap is not counted: a VM that swaps
labs runs them many times slower (OrbStack's zram swap also takes RAM).

### Image cache

`task lab:up` also starts one pull-through image cache for the whole Docker host,
[zot](https://zotregistry.dev) in [local/compose.cache.yml](../local/compose.cache.yml) (container and volume
`qcm-registry-cache`). Every slot and checkout shares it, so a new cluster pulls istio, Argo CD, Kiali, MinIO and the
other public images from the cache instead of the Internet; only the first pull of an image goes upstream.
It mirrors docker.io, quay.io, ghcr.io, registry.k8s.io, registry.istio.io, public.ecr.aws, ecr-public.aws.com,
mcr.microsoft.com and gcr.io, each under its own path (`/v2/docker.io/library/...`).

The cache is not published on the host. `prepare` and `prepare-azure` ask the lab sidecar (`op=mirror`) to connect it
to the node's network (the lab network at `.250`, or the Compose network of Floci Azure) and to write a containerd
`hosts.toml` per registry into the node's `certs.d`. containerd reads them at each pull, so the node is not
restarted, and it falls back to the upstream registry when the cache does not answer. Images that k3s pulls before
`prepare` (its own system images) still come from the Internet. `task lab:up REGISTRY_CACHE=false` leaves the cache
out; `task lab:stop-all` stops it with the labs, and `docker volume rm qcm-registry-cache` empties it.
`task lab:up` leaves a running cache as it is, also one made by a checkout on another commit, and warns when its
definition differs. After a change of `local/compose.cache.yml` apply it with `task lab:cache-recreate`, which refuses
while any lab runs (`FORCE=true` overrides). Checkouts older than this rule still recreate it on their `lab:up`.

**Warm-up.** zot syncs an image from upstream when its tag is first requested, and parallel first requests for one
repository collide: they wait for each other for minutes, and a lost race fails the sync. `task lab:up` therefore runs
`task lab:cache-warm`: it requests the application images of [bundle/manifest.yaml](../bundle/manifest.yaml)
(`app_images`) and the k3s system images one at a time under a lock of the Docker host
([local/cache-warm.sh](../local/cache-warm.sh)), so the first lab warms the cache and parallel labs find the images
cached. A cached tag is then served from the cache without asking the upstream registry for 24 hours
(`manifestCheckInterval` in [local/compose.cache.yml](../local/compose.cache.yml)); an upstream check that never answers
is abandoned after 4 minutes (`syncTimeout`) and the cached copy is served. After a restart of the cache the first
request of each tag checks upstream again. An upstream that refuses for a
while (429, 5xx) is retried with a growing pause, at most two minutes per image; an image the cache cannot serve is
skipped. The k3s system images in the task follow the k3s version of Floci.

### Download caches

Downloads of tools and lab machines also happen once per Docker host instead of once per checkout or lab.

**Helm charts and OpenTofu providers.** The tools containers of all checkouts of a user share the volume
`qcm-tool-cache-<uid>` ([compose.yml](../compose.yml)):

- `HELM_CONTENT_CACHE`, Helm's content cache. Helm names the files by the digest from the repository index and writes
  them atomically. The repository indexes stay per checkout and are still fetched on each deployment.
- `TF_PLUGIN_CACHE_DIR`, the provider cache. OpenTofu locks it, so parallel `init` runs may share it, and uses a cached
  provider only when it matches the checksums of the module's `.terraform.lock.hcl`.

`docker volume rm qcm-tool-cache-<uid>` empties both (after `task tools:down` in each checkout); `.terraform` folders
link into the cache, so the next `init` fills them again.

**Nexus archive.** `task lab:up` of customer1 AWS runs `task lab:nexus-cache`: it downloads the archive of the stack's
`nexus_version` (about 500 MB, [local/nexus-cache.sh](../local/nexus-cache.sh)) into the volume `qcm-artifact-cache`,
checks it against the SHA-256 that Sonatype publishes (asked again on every run, so a version that was published again
is downloaded again; if the checksum cannot be fetched, the one stored with the file decides), and connects the server of
[local/compose.artifacts.yml](../local/compose.artifacts.yml) to the lab network at `.249`. The Nexus instance
downloads from there (variable `nexus_archive_mirror`, set only by the lab stack and ignored without
`local_endpoint`); it still reads the checksum from Sonatype and fails the installation on a mismatch. There is no
fallback: if the cache cannot be filled, `lab:up` fails, and if the instance cannot get the file, the installation
fails. The first `lab:up` of a host or of a new version waits for the download; an interrupted one continues on the next
run. Two first `lab:up` calls at the same moment on a host without the cache server can both try to create it; run the
one that failed again. After a change of the compose file, `task lab:nexus-cache-recreate` replaces the server when no
lab runs.

`task lab:up NEXUS_CACHE=false` lets the instance download from the Internet as a real one does. The mirror address is
part of the instance's user data: switching `NEXUS_CACHE` on a deployed lab makes the next apply replace the Nexus
instance.

Both volumes have the label `qcm.cache`. Docker keeps a volume while a container uses it (tools containers, the cache
server); once none does, `docker volume prune --all` deletes it. Keep them with
`docker volume prune --all --filter 'label!=qcm.cache'`.

## Configuration and stored data

| Path | Purpose |
|---|---|
| `local/compose.yml` | Floci API on 4566, UI on 4500, ALB HTTP entry point on 80; lab sidecar on 127.0.0.1:4590 (slot 0; see [Parallel lab environments](#parallel-lab-environments)) |
| `local/compose.azure.yml` | Floci Azure API on 4577, AKS APIs on 6600–6699; lab sidecar on 4591 (slot 0) |
| `.local-runtime/lab.env` | The lab environment of the checkout (`local/lab-env.sh`) |
| `local/compose.cache.yml` | The pull-through image cache shared by all labs of the host ([Image cache](#image-cache)) |
| `local/compose.artifacts.yml` | The Nexus archive cache shared by all labs of the host ([Download caches](#download-caches)) |
| `local/settings.json` | Region and the DNS servers of the k3s nodes; endpoint, network and addresses come from `lab.env` |
| `local/settings.example.json` | A template for a new machine |
| `stacks/customers/<customer>/aws/_defaults.yaml` | OpenTofu endpoint, local_lab, NO_PROXY |
| `local/floci-data/`, `local/floci-azure-data/` | Persisted Floci API data (kept across `lab:stop`, removed by `lab:release`) |
| `.local-runtime/` | Kubeconfigs, nodes.json with node IP and generation, the provider cache |
| `components/terraform/.../terraform.tfstate.d/` | Per-workspace OpenTofu state |
| Docker volumes | k3s/EC2/registry data stored separately from repository files |

Settings, runtime files, state, and Floci data are excluded from Git. AWS CLI profiles live in `.local-runtime/home`.
The lab sidecar runs on the host network, listens on 127.0.0.1 only and accepts POST requests with the token in
`.local-runtime/lab-token` (written by `task lab:up`); it moves a node only within the lab network or Floci's VPC
networks. The lab network (`aws-local_default` in slot 0) is external to Compose: it is the lease of the lab
environment, created by `local/lab-env.sh acquire`; a slot-0 network from an older lab keeps its subnet.
Removing runtime files does not delete resources. Clearing Floci data while retaining populated OpenTofu state causes a mismatch.

Create `local/settings.json` on a new machine as in [First run](getting-started.md#3-get-the-repository-and-create-settings).

The stacks set NO_PROXY to localhost,127.0.0.1,::1,floci for their tools, and local/lab.sh extends it; download
proxies come from the shell ([proxies](getting-started.md#4-network-access-proxies-and-providers)).

## CI

[ci.yml](../.github/workflows/ci.yml) runs on pull requests and on `main` with the tasks above:

| Job | What it runs |
|---|---|
| `image-local` | Pull requests from a fork (no write token) and from Renovate (not published before review): builds `task image:release` with a read-only token and passes the image on as an artifact |
| `image` | All other runs: builds the tools image and publishes it to GHCR (`<repository>-tools:<commit>`, `latest` on `main`); the only job with `packages: write` |
| `validate` | `task doctor`, then `task test` with that image |
| `deploy` | `task doctor`, then `task e2e` per matrix entry (customer1 AWS, customer2 AWS, customer1 Azure); on failure `task lab:diagnostics` |

`Quality gate` ([lint.yml](../.github/workflows/lint.yml)) runs `task lint` and `task docs:diagrams:check` ([quality gate](quality-gate.md)).

`Bundle` ([bundle.yml](../.github/workflows/bundle.yml)) builds and publishes the offline bundle on a `bundle-*` tag or
a manual run ([bundle release](vm-installation.md#bundle-from-a-github-release)).

`Validate Renovate Config` ([renovate-config-lint.yaml](../.github/workflows/renovate-config-lint.yaml)) checks
[renovate.json](../renovate.json) when it or the workflow changes, every Monday and on a manual run. On Monday and on
a manual run it also checks that Renovate updates this repository and opens an issue when it does not, for example in
a fork with Actions enabled or before the Mend Renovate app is installed. In such a repository set the Actions
variable `RENOVATE_HEALTH_CHECK` to `false` and close that issue by hand: the check of renovate.json still runs.

To repeat a failed deploy locally, run `task e2e` with the `vars` of its matrix entry.

## Validation and recovery

```bash
task test
task run -- atmos workflow deploy-staging -f customers/customer1/staging-terraform --dry-run
task run -- atmos workflow destroy-staging -f customers/customer1/staging-terraform --dry-run
task run -- atmos workflow destroy-services -f customers/customer1/staging-terraform --dry-run
task run -- atmos workflow destroy-infra -f customers/customer1/staging-terraform --dry-run
```

Parallel-group dry-run does not execute child workflows; inspect them separately.
`task test` downloads providers and `task test:render` renders charts; neither applies infrastructure.
Failures leave already-created resources in place. Do not reuse a plan after state changes.
The main deployment regenerates plans. To resume application installation from a known step, for example from the
parallel group `releases` (Istio then Kiali, Argo CD, MinIO then Headlamp; Helm skips releases that are
already up to date):

```bash
task run -- atmos workflow deploy-platform -f customers/customer1/staging-terraform --from-step releases
```

Newer Floci attaches the k3s node to a Docker network of its VPC and manages it; `prepare` then never stops the node.
Floci also keeps a deleted cluster's k3s data in the volume `floci-aws-[sN-]eks-<cluster>`, and a new cluster with the same
name reuses it: k3s then fails on the earlier node address (`failed to find interface with specified node ip` in
`docker logs floci-aws-[sN-]eks-<cluster>`). Floci Azure keeps the node data of a deleted AKS cluster the same way, in
`floci-az-aks-<id>`. `task lab:destroy` and `task lab:release` remove such volumes of both clouds once no container uses them. A cluster
that already fails this way needs to be recreated: destroy what does not need its API, remove the volume, deploy again:

```bash
for c in load-balancer kubernetes network; do task run -- atmos terraform destroy $c -s customer1-aws-staging -auto-approve -refresh=false </dev/null; done
```

```bash
docker volume ls -q --filter dangling=true | grep -E '^floci-aws-(s[0-9]+-)?eks-' | xargs -r docker volume rm
```

For Docker Address already in use, compare `docker network inspect <QCM_LAB_NETWORK>` (`task lab:env`; `aws-local_default` in slot 0) with nodes.json.
The workflow creates Kubernetes before Nexus, which prevents a new collision but does not repair an existing one.
Do not delete state or shared Docker networks to bypass the failure.
For local Floci HTTP 502, check proxy bypass. For slow Nexus startup, inspect
/var/log/nexus-install.log and /opt/sonatype-work/nexus3/log/nexus.log inside its EC2 container.
A Helm release that fails with `context deadline exceeded` while its pod is still pulling an image (a slow first
pull) needs more time, not a fix: raise `helm_timeout` (seconds; default 600, the lab stacks set 1200) in the
stack's top-level `helmfile.vars` section, or per component in `components.helmfile.<name>.vars`, then resume the
workflow from the failed step with `--from-step`. In the customer1 workflows, Istio, Kiali, Argo CD, MinIO and Headlamp
belong to the step `releases`.
A chart download that fails with `Client.Timeout exceeded while awaiting headers` (GitHub release assets sometimes
answer slowly) is retried: a `prepare` hook of each release (`components/helmfile/warm-chart.sh`, shared through
`components/helmfile/warm-chart-hook.yaml`) puts the chart into helm's content cache with up to 5 attempts
(`CHART_WARM_ATTEMPTS`) before helm diff and upgrade, which then read it
from the cache. The cache is per checkout (`.local-runtime/home/.cache/helm/content`), so the first deploy of a new
checkout downloads each chart once. Each attempt and its error are printed after `hook[prepare] logs |` (stdout only;
helmfile drops a hook's stderr). If all attempts fail, the step fails with helm's own error: resume it with
`--from-step` (`releases` for the applications in that step).

## Lab internals

How the lab tasks work inside, for changing them.

### Entry points

| Entry point | Where it runs | Behavior |
|---|---|---|
| `task lab:up` / `lab:stop` | Host (devbox shell) | Compose up with health wait / stop of the emulator; data is kept, customer resources are not deleted |
| `task test` | Host → tools container | Stacks, `tofu fmt`, init (no backend), validate and tests of all modules, script syntax, operator Taskfile |
| `task test:render STACK=...` | Host → tools container | Renders the Helmfile components of a stack without applying them |
| `task -d local prepare STACK=...` | Tools container | After Kubernetes creation: fixes node networking, webhook and DNS, configures AWS access and kubeconfig, waits for node and CoreDNS (`local/lab.sh prepare`) |
| `task -d local prepare-azure STACK=...` | Tools container | Writes the AKS kubeconfig with the published API port, waits for nodes and CoreDNS (`local/lab.sh prepare-azure`) |
| `task -d local logs:run STACK=... -- <command>` | Tools container | Runs the command (with `secrets/STACK.yaml` if it exists) and writes `.local-runtime/logs/STACK-<time>-<pid>-<ok\|failed>.tar.gz`; uploads it when `LOGS_UPLOAD_URL` is set. `lab:deploy` and `lab:destroy` use it; in CI the archives of each deploy job are the artifact `logs-<stack>-attempt<N>` (14 days). See [Run logs](vm-installation.md#run-logs) |
| `task -d local trust-azure` | Tools container | Downloads and trusts the Floci Azure CA (`lab:up CLOUD=azure` runs it) |
| `local/lab.sh nexus-endpoint-json` | Tools container, by OpenTofu | External program for Floci: reads instance_id from stdin JSON, waits for the published port, returns URL JSON. Timeout 600 seconds (`NEXUS_ENDPOINT_TIMEOUT`), polling every 5 seconds. Does not check application readiness |
| `local/lab/lab-api.sh` | Lab sidecar | The Docker operations of lab.sh (node repair, published ports) behind a small HTTP API |

`lab:up` does not wait for Argo CD or Nexus. Floci itself may restore persisted resources.
`prepare` is called by the workflows after the Kubernetes apply; do not run it before a first deployment.
It requires a local stack with `settings.local_lab: true`.

### Invocation chain

```text
User (devbox shell)
├─ task lab:up → Docker Compose → Floci + UI + lab sidecar; tools container
├─ task lab:deploy → tools container: Atmos deploy workflow → OpenTofu network, Kubernetes
│  └─ access → task -d local prepare → local/lab.sh prepare
│     ├─ Atmos describe → selected stack configuration
│     ├─ AWS CLI → local Floci EKS/EC2/IAM/STS
│     ├─ lab sidecar (HTTP) → Docker: k3s network and node settings
│     └─ AWS CLI + kubectl → profile, kubeconfig, access checks
│  after access succeeds → parallel branches
│     ├─ OpenTofu Nexus → single apply with provider readiness
│     │  └─ external provider → local/lab.sh nexus-endpoint-json → lab sidecar → URL
│     │     └─ OpenTofu HTTP provider → Nexus readiness
│     └─ Helmfile → applications → OpenTofu load-balancer
├─ task lab:destroy → Atmos destroy workflow → customer resource deletion
└─ task lab:stop → Docker Compose stop
```

`lab:up` does not deploy, deploy does not start the emulator, and `lab:stop` does not destroy.
These are separate operations with separate results; `task e2e` chains them as CI does.

### Configuration producers and consumers

| Setting | Consumer | Effect |
|---|---|---|
| lab.env QCM_LAB_AWS_PORT, settings.json region | local/lab.sh | AWS CLI target during access preparation |
| lab.env QCM_LAB_NETWORK | local/lab.sh, lab sidecar | Docker network of the k3s node |
| `LAB_NET_PREFIX` (slot 0), slot number | local/lab-env.sh | Lab network addressing on creation |
| dnsServers | lab sidecar node repair | nameserver entries inside the k3s container |
| STACK=customer1-aws-staging | prepare | Stack queried from Atmos |
| vars.environment | local/lab.sh and OpenTofu components | Customer cluster, IAM user, and VM identity |
| vars.local_endpoint and vars.region | OpenTofu providers | Cloud API target |
| Final stack env.KUBECONFIG | Helmfile launched through Atmos | Cluster access for charts |
| load-balancer.vars.kubeconfig_path | OpenTofu ALB Kubernetes provider | Access to existing Services |

Local settings and Atmos defaults are separate inputs for separate consumers. Changing one does not update the other;
keep the region aligned; endpoints follow the lab environment on both sides. Stack kubeconfig paths are relative to component directories.
Prepare writes the actual kubeconfig under the repository root's runtime directory.

### lab:up: actions and result

`task lab:up` writes the sidecar token once, leases the lab environment of the checkout (its network, see
[Parallel lab environments](#parallel-lab-environments)), then runs
`docker compose --env-file .local-runtime/lab.env -f local/compose.yml up -d --build --wait`: it builds the lab sidecar, starts Floci, its UI and the
sidecar, and waits for their health checks. Then it starts the tools container (and, for Azure, trusts the CA).

The result is an available Floci API and UI. Customer VPC, cluster, Nexus, and applications are created by deployment.
Floci uses the Docker socket to create k3s, EC2, registry, and port-forwarding containers as APIs are called.
Those containers are not separate services in our Compose file. The tools container has no Docker CLI or socket:
the lab sidecar does the few Docker operations that access preparation needs.

### prepare: inputs, actions, outputs

`task -d local prepare STACK=<stack>` runs `local/lab.sh prepare`:

1. It reads the argocd component's configuration through Atmos. Argo CD is only the configuration lookup target;
   an installed Argo CD server is not required for this lookup.
2. environment=customer1-staging determines cluster customer1-staging-eks, container floci-aws-eks-customer1-staging-eks,
   AWS profile floci-customer1-staging, and IAM user customer1-staging-kubectl.
3. It queries EKS/EC2 for the node address and compares createdAt with nodes.json to identify cluster generations.
4. The lab sidecar pins the IP, stopping and reconnecting the container when needed, fixes the token webhook,
   the floci hosts entry and DNS, starts a stopped node, and waits for its Kubernetes API.
5. It checks the profile identity, creates an access key for the OpenTofu-created IAM user when necessary,
   and saves credentials, region and endpoint in the AWS CLI profile.
6. It writes the kubeconfig with an `aws eks get-token` exec configuration, verifies authentication,
   and waits for Ready nodes and Available CoreDNS.

Prepare changes container configuration and access settings; it is not just a read-only configuration display.
Success means subsequent application steps can access the cluster.

| Output | Subsequent consumer |
|---|---|
| .local-runtime/nodes.json | Future preparation of the same cluster |
| .local-runtime/kubeconfig-customer1-aws-staging.yaml | kubectl, Helmfile, OpenTofu ALB Kubernetes provider, Kiali CR deletion |
| AWS profile floci-customer1-staging | AWS CLI token generation for kubectl/Helm/Kubernetes provider |
| Fixed node network, hosts, DNS, webhook | k3s and its applications |

To restore access to an existing cluster manually, for example after the tools container was recreated:

```bash
task ops -- prepare STACK=customer1-aws-staging
```

### Stop and configuration checks

`task lab:stop` stops Floci, its UI and the sidecar through Compose.
Success confirms those services stopped, not that customer resources were deleted.
Files and Docker volumes remain; run a successful destroy before stopping the environment.

`task test` checks stacks (including that every `dependencies.components` entry names a component of the same stack),
OpenTofu formatting and module validity (with `tofu test`), the Bash syntax and the operator Taskfile. `task test:render STACK=customer1-aws-staging` renders the Helmfile components.
Passing these checks does not verify cloud APIs or application runtime health.

## Nexus readiness details

### OpenTofu-managed readiness

`task lab:deploy` runs `deploy-staging` of [staging-terraform.yaml](../workflows/customers/customer1/staging-terraform.yaml);
the order, the readiness check inside the single Nexus apply and the real AWS case are in
[Workflows and readiness](architecture.md#workflows-and-readiness).

For local Floci, `data.external.nexus_endpoint` in `components/terraform/aws/nexus/readiness.tf` runs
`local/lab.sh nexus-endpoint-json` after the VM and HTTP ingress rule are created. The external
provider passes the instance ID as JSON on stdin. The script asks the lab sidecar for the host port that
`floci-aws-[sN-]ec2-fwd-<instance-id>-8081` publishes, waiting up to 600 seconds (`NEXUS_ENDPOINT_TIMEOUT`) with a 5-second
polling interval, and
returns `{"url":"http://127.0.0.1:<port>/service/rest/v1/status/writable"}` on stdout. It does not install anything,
create containers, call Atmos, or send HTTP requests to Nexus. Failure to resolve the port fails the apply.
The HTTP data source consumes this URL and performs application readiness retries within the same apply.
This local integration needs the lab sidecar (`task lab:up`) on the OpenTofu host.
The script is not called for real AWS, when readiness is disabled, or when an explicit readiness URL is supplied.
No URL environment variable or manual script invocation is required. Stack validation and workflow dry-runs do not verify a complete deployment.

The HTTP provider retries failed connections and retryable HTTP errors up to 120 times, with 10-second delays
(20 minutes) and a 5-second per-request timeout. A postcondition requires HTTP 200. When the install script
fails, the user data answers HTTP 410 with the body `nexus-install failed`, and the apply stops at once. Waiting
does not restart installation or repair failed user-data. The Nexus catalog enables readiness for direct component apply too; the destroy
workflow explicitly disables it.

local/lab.sh obtains stack JSON through `atmos describe ... --file` and removes its temporary files.
CLI diagnostics are not parsed as JSON.
Nexus user-data waits up to 10 minutes for the apt locks, because Floci installs its own packages on the same machine
at boot; the Nexus download must finish within 14 minutes of the script's start.
ALB uses the customer1 stack's kubeconfig_path, matching Prepare's output file.
