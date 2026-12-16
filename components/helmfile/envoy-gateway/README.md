# envoy-gateway

Installs the entry into the cluster: the Gateway API CRDs (standard channel), the Envoy Gateway controller from the
`gateway-helm` chart into the `envoy-gateway-system` namespace, and the Gateway `entry` in the `ingress` namespace. The
consoles and traefik attach their HTTPRoutes to that Gateway, and the cloud load balancer of a stack forwards to its
Service.

## Notes

- Without `nexus_charts` the `gateway-helm` chart comes from `oci://docker.io/envoyproxy`, pinned by version and
  digest (`chart_digest`); with it, from the Nexus chart repository.
- The Gateway API (standard channel) and Envoy Gateway CRDs are local charts, `charts/crds-gateway-api`,
  `crds-envoyproxy`, `crds-envoy-gateway-a` and `crds-envoy-gateway-b`, written by `task envoy-gateway:crds` from
  the `gateway-crds-helm` chart that `crds.yaml` pins. One release with all of them exceeds the 1 MiB limit of the
  Secret in which Helm keeps a release, so `crds.yaml` splits them. As templates of a release they show in
  `helmfile diff` and are upgraded by `helmfile apply`. istio mode installs only `crds-gateway-api`.
- Every CRD carries `helm.sh/resource-policy: keep`: helmfile destroy leaves the CRDs and every Gateway, route and
  policy in the cluster. To remove them from a cluster, after the applications, istio and this component are
  destroyed and no object of their kinds is left (`kubectl get gateways,httproutes -A`):
  `kubectl delete --ignore-not-found -f charts/crds-envoy-gateway-a/templates -f charts/crds-envoy-gateway-b/templates -f charts/crds-envoyproxy/templates`,
  then `kubectl delete --ignore-not-found -f charts/crds-gateway-api/templates` (the admission policy of that chart
  has no keep annotation and is already gone). Deleting a CRD deletes every object of its kind, the HTTPRoutes of the
  applications included. Keep the Gateway API CRDs when istio or anything else still uses them.
- New version: set `chart_version` and `chart_digest` in `stacks/catalog/helmfile/envoy-gateway.yaml` and `version`
  and `digest` in `crds.yaml`, run `task envoy-gateway:crds`, review the change of the generator output and commit
  it. A pin bump alone fails `task test`, which compares the charts with what the task writes and checks that no
  release grows above 800 KiB (then move a CRD to another list of `crds.yaml`). Renovate updates neither file.
- Moving a CRD. A CRD moved to another list of `crds.yaml` stays in the cluster (keep) with the ownership annotations
  of its old release, and the new release refuses it ("invalid ownership metadata"). Before the next `helmfile apply`
  of a running cluster, hand it to the new release:
  `kubectl annotate crd <name> meta.helm.sh/release-name=<new chart> --overwrite`, then apply. The release namespace
  stays `envoy-gateway-system`. helmfile diff does not show the removal of a kept CRD, so apply leaves the old
  release as it was; `helmfile sync` of the component once afterwards drops the CRD from the old release, and keep
  leaves it in the cluster. helmfile's `takeOwnership` is not set on these releases: it would also take CRDs that
  another installer manages, such as Gateway API CRDs that a managed cluster installs itself.
- `stacks/catalog/helmfile/entry-istio.yaml` makes istiod the entry instead: the CRDs and the Gateway stay, the
  controller is not installed, and the Service is `entry-istio`.
- The catalog also sets the `route` var of `argocd`, `kiali`, `minio`, `headlamp` and `traefik`: each of them installs
  an `<app>-route` release from `charts/route` when this catalog is imported.
- On AWS a Service of type `LoadBalancer` gets the annotation
  `service.beta.kubernetes.io/aws-load-balancer-additional-resource-tags` with the cost-allocation tags, `cost_tags` of
  this component and the run tags ([Cost-allocation tags](../../../docs/deployment.md#cost-allocation-tags)). Tags that
  a stack sets in `entry.service.annotations` stay in front of them.
- Install it before istio and the applications, and remove it after them: the routes need the CRDs, and istiod finds
  them at start.

<!-- BEGIN_CATALOG_DOCS -->
## Parameters

Defaults of `components.helmfile.envoy-gateway.vars` in `stacks/catalog/helmfile/envoy-gateway.yaml`; a stack overrides any of them.

| Name | Catalog default |
| --- | --- |
| `chart_version` | `1.10.0` |
| `chart_digest` | `sha256:62fe8cca72a8770bb33900dd5c0990011ab98f2d6f4420c449ce44b1ca4eebe6` |
| `class` | `envoy` |
| `values` | map: `global`, `config`, `deployment` |
| `entry` | map: `namespace`, `service`, `replicas`, `resources`, `routeNamespaces`, `tlsSecret`, `healthCheckPath` |

Optional, without a catalog default (set by the stack or by `helmfile.vars`): `helm_timeout`, `nexus_charts`.

## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| every instance | `KUBECONFIG` of the stack | the Kubernetes cluster of the stack (component `kubernetes` or `kubemarine`) | — |
| every helmfile component | `helmfile.vars.nexus_charts` | `nexus` (`.vms[0].internal_address`) | `stacks/catalog/kubemarine/offline.yaml` |
<!-- END_CATALOG_DOCS -->
