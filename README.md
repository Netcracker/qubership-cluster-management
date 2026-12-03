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

## Developer tasks

From a Linux shell with Docker and Docker Compose (a Linux VM, WSL 2) and [Devbox](https://www.jetify.com/devbox),
in the repository root. `devbox shell` brings [Task](https://taskfile.dev) and the other developer tools
([devbox.json](devbox.json)); the infrastructure tools run in a container of the tools image, rebuilt when the
Dockerfile changes:

```bash
devbox shell
task --list                       # everything below and more
task test                         # stacks, module validation and tests, script syntax; changes nothing
task lint                         # quality gate: tflint, Trivy (misconfiguration, secrets), yamllint; Docker only
task e2e                          # what CI deploys: Floci up, deploy, check, destroy, release (CLOUD=azure; KEEP=true keeps the lab; customer2 has no destroy workflow: CUSTOMER=customer2 KEEP=true)
task tools:shell                  # a shell with Atmos, OpenTofu, kubectl, Kubemarine...
task image:release                # the linux/amd64 tools image, as CI builds it (qcm-tools:local)
task docs:diagrams                # regenerate docs/diagrams (manual; docs:diagrams:check compares)
```

## Documentation

1. [First run with Floci](docs/getting-started.md): install, `task test`, the local AWS or Azure lab.
1. [Local development](docs/local-development.md): lab tasks, parallel labs, image cache, CI, recovery.
1. [Tools image](docs/tools-image.md): the tools in the image, their versions, and how to add or bump one.
1. [AI-assisted development](docs/ai-assisted-development.md): how one contributing team works with parallel AI sessions.
1. [Windows laptop (WSL 2)](docs/windows-wsl.md): WSL, Docker, checkout, VPN and proxy on a Windows laptop.
1. [Quality gate](docs/quality-gate.md): `task lint`, its scanners and accepted findings.
1. [VM installation](docs/vm-installation.md): Kubemarine, the offline bundle and its GitHub release.
1. [Deploy to real cloud accounts](docs/deployment.md): Azure and Google Cloud accounts, API access, cost-allocation tags.
1. [Upgrading](docs/upgrading.md): what to do on an existing checkout or stack after a change.
1. [Architecture](docs/architecture.md) and its [diagrams](docs/diagrams/README.md): layout, imports, workflows, values.
