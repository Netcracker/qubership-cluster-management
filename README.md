# Qubership Cluster Manager

Deploy Kubernetes infrastructure and applications with Atmos, OpenTofu, and Helmfile.
Customer stacks combine reusable components with cloud and environment settings.
Workflows define the order of deployment and deletion.

| Deployment path | How Kubernetes is installed | Start here |
|---|---|---|
| Managed Kubernetes | OpenTofu uses the cloud Kubernetes API. The local AWS and Azure scenarios use Floci. | [First run with Floci](docs/getting-started.md) |
| Kubemarine on VMs | OpenTofu creates VMs. Kubemarine installs Kubernetes over SSH using an offline bundle served by Nexus. | [VM installation on AWS and Azure](docs/vm-installation.md) |

Both paths use shared Helmfile components. Managed stacks use public chart repositories.
Kubemarine stacks use the chart repository and versions from the Nexus bundle.

## Quick start

In the repository root, on Linux or WSL 2 with Docker, Docker Compose and [Devbox](https://www.jetify.com/devbox).
The first time, follow [First run with Floci](docs/getting-started.md); on Windows, set up
[WSL 2](docs/windows-wsl.md) first.

```bash
devbox shell
task --list                       # every task
task test                         # stacks, modules and scripts; changes nothing
task lint                         # quality gate
task e2e                          # local AWS lab: up, deploy, check, destroy, release (CLOUD=azure, CUSTOMER=customer2, KEEP=true)
```

`task e2e` deploys a whole lab and takes the longest on its first run, with an empty image cache.
The other tasks and the tools container: [Devbox, Taskfiles and the tools container](docs/local-development.md#devbox-taskfiles-and-the-tools-container).
What to run for each case, and in which order: [Lab cheat sheet](docs/local-development.md#lab-cheat-sheet).

## Documentation

1. [First run with Floci](docs/getting-started.md): install, `task test`, the local AWS or Azure lab.
1. [Local development](docs/local-development.md): lab tasks, parallel labs, image cache, CI, recovery.
1. [Tools image](docs/tools-image.md): the tools in the image, their versions, and how to add or bump one.
1. [AI-assisted development](docs/ai-assisted-development.md): how one contributing team works with parallel AI sessions.
1. [Windows laptop (WSL 2)](docs/windows-wsl.md): WSL, Docker, checkout, VPN and proxy on a Windows laptop.
1. [Quality gate](docs/quality-gate.md): `task lint`, its scanners and accepted findings.
1. [VM installation](docs/vm-installation.md): Kubemarine, the offline bundle and its GitHub release.
1. [Deploy to real cloud accounts](docs/deployment.md): AWS, Azure and Google Cloud accounts, VMs, backup, API access,
   cost-allocation tags.
1. [Upgrading](docs/upgrading.md): what to do on an existing checkout or stack after a change.
1. [Architecture](docs/architecture.md) and its [diagrams](docs/diagrams/README.md): layout, imports, workflows, values.
