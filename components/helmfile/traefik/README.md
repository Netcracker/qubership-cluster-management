# traefik

Installs Traefik from the `traefik` chart into the `traefik` namespace. It is the Ingress controller inside the
cluster, behind the entry Gateway: the HTTPRoute of its hosts comes from the envoy-gateway catalog, and the readiness
examples use it as their ingress controller.

<!-- BEGIN_CATALOG_DOCS -->
## Parameters

Defaults of `components.helmfile.traefik.vars` in `stacks/catalog/helmfile/traefik.yaml`; a stack overrides any of them.

| Name | Catalog default |
| --- | --- |
| `chart_version` | `42.3.0` |
| `values` | map: `service`, `providers` |

Optional, without a catalog default (set by the stack or by `helmfile.vars`): `helm_timeout`, `route`.

## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| every instance | `KUBECONFIG` of the stack | the Kubernetes cluster of the stack (component `kubernetes` or `kubemarine`) | — |
| every helmfile component | `helmfile.vars.nexus_charts` | `nexus` (`.vms[0].internal_address`) | `stacks/catalog/kubemarine/offline.yaml` |
<!-- END_CATALOG_DOCS -->
