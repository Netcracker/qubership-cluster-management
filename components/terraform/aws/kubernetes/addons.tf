# Managed add-ons, OIDC provider and IAM roles for service accounts. Add-ons marked before_nodes (the CNI, kube-proxy)
# are installed with the cluster; the others (coredns, the CSI driver) wait for the node groups, because they stay
# degraded without nodes.
module "irsa" {
  count  = var.irsa_enabled ? 1 : 0
  source = "./modules/eks-irsa"

  cluster_name           = local.cluster.name
  oidc_issuer_url        = local.cluster.oidc_issuer
  existing_oidc_provider = !local.create_cluster
  # A role of irsa_role_arns belongs to the owner of the cluster: it is not created and gets no policy attachments.
  roles                = { for k, r in var.irsa_roles : k => r if !contains(keys(var.irsa_role_arns), k) }
  permissions_boundary = var.irsa_permissions_boundary
}

locals {
  # An add-on names its role by the short name of irsa_roles.
  irsa_role_arns = merge(var.irsa_enabled ? module.irsa[0].role_arns : {}, var.irsa_role_arns)

  # An add-on with enabled = false is not managed here (its owner installed it).
  addons = {
    for k, a in var.addons : k => {
      before_nodes = a.before_nodes
      addon = {
        version                     = a.version
        configuration_values        = a.configuration_values
        resolve_conflicts_on_update = a.resolve_conflicts_on_update
        preserve                    = a.preserve
        service_account_role_arn    = a.irsa_role == null ? null : local.irsa_role_arns[a.irsa_role]
      }
    } if a.enabled
  }
}

module "addons_before_nodes" {
  source = "./modules/eks-addons"

  cluster_name = local.cluster.name
  addons       = { for k, a in local.addons : k => a.addon if a.before_nodes }

  ebs_volume_tags = local.cost_tags
}

module "addons" {
  source = "./modules/eks-addons"

  cluster_name = local.cluster.name
  addons       = { for k, a in local.addons : k => a.addon if !a.before_nodes }

  ebs_volume_tags = local.cost_tags

  depends_on = [module.node_groups]
}
