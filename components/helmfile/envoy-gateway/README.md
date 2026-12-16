# envoy-gateway

Installs Envoy Gateway (Gateway API implementation) into a Kubernetes cluster and creates the
`GatewayClass`, `EnvoyProxy` and `Gateway` resources. Optionally deploys a demo backend
(`go-httpbin`) and `HTTPRoute` for a smoke test.

## Azure VM (Kubemarine) adaptation

Unlike the EKS guide in `envoy/`, the VM cluster has no cloud load balancer controller, so the
Envoy data-plane Service is a `NodePort` instead of an AWS NLB:

- `envoyService.type: NodePort`, fixed node port `30086` for the Gateway HTTP port `80`
  (`envoyService.patch`);
- `externalTrafficPolicy: Cluster`, because the two Envoy replicas are not on every node;
- the node port must be opened in the node NSG: the Azure Kubemarine stack manifest overrides
  `components.terraform.vms.vars.ports` with `[22, 80, 443, 6443, 30086]`;
- the control plane and data-plane images (`docker.io/envoyproxy/gateway:v1.10.1`,
  `docker.io/envoyproxy/envoy:distroless-v1.40.2`) and the chart are listed in
  `bundle/manifest.yaml` and served from Nexus in offline VM stacks.

## Usage

The component is imported by `stacks/catalog/helmfile/envoy-gateway.yaml`; the Azure Kubemarine
stack template (`stacks/customers/customer1/azure/staging-kubemarine.yaml.example`) imports it,
enables the demo and adds the `envoy-gateway` step to `deploy-apps`.

In the VM stack, `stacks/catalog/kubemarine/offline.yaml` supplies `chart_version` from
`bundle/manifest.yaml`, so rebuild the bundle (`bundle/build.sh`) and reload Nexus
(`lab.sh nexus-load <stack>`) after changing versions. With access open:

```bash
bash ./local/lab.sh run customer1-azure-staging-kubemarine \
  atmos workflow deploy-apps -f customers/customer1/kubemarine/azure
```

Check the resources:

```bash
kubectl get gatewayclass eg
kubectl get gateway eg -n default
kubectl get httproute demo -n default
kubectl get svc -n envoy-gateway-system -l gateway.envoyproxy.io/owning-gateway-name=eg
```

Smoke test through the jump-host SOCKS tunnel (any node internal address, `Host` header):

```bash
node=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[0].address}')
curl --socks5-hostname 127.0.0.1:1080 -H "Host: demo.example.com" \
  "http://${node}:30086/get" | head -20
```

Or via port-forward on the Envoy Service (`.local-runtime/kubeconfig-<stack>.yaml`).

Remove with `helmfile destroy envoy-gateway`. The chart installs the Gateway API and Envoy
Gateway CRDs from its `crds/` directory; Helm does not upgrade CRDs on a chart upgrade, so apply
CRD updates separately (see the Envoy Gateway upgrade notes).
