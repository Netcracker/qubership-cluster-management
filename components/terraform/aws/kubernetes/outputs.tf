output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = local.cluster.name
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint of the cluster"
  value       = local.cluster.endpoint
}

output "cluster_ca_data" {
  description = "Certificate authority data of the cluster, base64"
  value       = local.cluster.ca_data
}
output "oidc_provider_arn" {
  description = "OIDC provider of the cluster, null without IRSA"
  value       = try(module.irsa[0].oidc_provider_arn, null)
}

output "addon_versions" {
  description = "Installed version of each managed add-on"
  value       = merge(module.addons_before_nodes.versions, module.addons.versions)
}

output "node_group_names" {
  description = "Names of the managed node groups by short name"
  value       = { for k, g in module.node_groups : k => "${var.environment}-${k}" }
}
