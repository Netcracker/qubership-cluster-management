locals {
  configuration_values = {
    for k, a in var.addons : k => length(a.configuration_values) > 0 ? jsonencode(a.configuration_values) : null
  }

  # The CSI driver creates the volumes of PersistentVolumeClaims, out of reach of the provider's default_tags. Its
  # other settings stay; a tag of ebs_volume_tags wins over one of the same name in extraVolumeTags.
  ebs_csi_values = {
    for k, a in var.addons : k => jsonencode(merge(a.configuration_values, {
      controller = merge(try(a.configuration_values.controller, {}), {
        extraVolumeTags = merge(try(a.configuration_values.controller.extraVolumeTags, {}), var.ebs_volume_tags)
      })
    })) if k == "aws-ebs-csi-driver" && length(var.ebs_volume_tags) > 0
  }
}

# EKS managed add-ons (vpc-cni, kube-proxy, coredns, aws-ebs-csi-driver, ...), one for_each over typed inputs.
# Conflicts are overwritten on create: the add-on takes over the objects EKS installed itself.
resource "aws_eks_addon" "this" {
  for_each = var.addons

  cluster_name                = var.cluster_name
  addon_name                  = each.key
  addon_version               = each.value.version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = each.value.resolve_conflicts_on_update
  service_account_role_arn    = each.value.service_account_role_arn
  preserve                    = each.value.preserve
  configuration_values        = lookup(local.ebs_csi_values, each.key, local.configuration_values[each.key])

  tags = var.tags
}
