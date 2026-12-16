output "versions" {
  description = "Installed version of each add-on"
  value       = { for k, a in aws_eks_addon.this : k => a.addon_version }
}

output "configuration_values" {
  description = "Settings sent to each add-on as JSON, null for the defaults"
  value       = { for k in keys(var.addons) : k => lookup(local.ebs_csi_values, k, local.configuration_values[k]) }
}
