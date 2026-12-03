output "vpc_id" {
  description = "ID of the VPC (the created one, or `existing_vpc_id`)"
  value       = local.vpc_id

  precondition {
    condition     = (var.existing_vpc_id == null) == (var.existing_subnet_ids == null)
    error_message = "existing_vpc_id and existing_subnet_ids must be set together: set both or neither."
  }

  precondition {
    condition     = local.existing || (var.vpc_cidr != null && var.subnets != null)
    error_message = "vpc_cidr and subnets are required unless existing_vpc_id and existing_subnet_ids are set."
  }

  precondition {
    condition     = var.existing_vpc_id == null || length(var.vpc_endpoints) == 0
    error_message = "vpc_endpoints are not created in an existing VPC: the VPC owner creates them; remove vpc_endpoints from the stack."
  }
}

output "vpc_cidr" {
  description = "Primary IPv4 address range of the VPC (secondary CIDR blocks of an existing VPC are not included)"
  value       = local.vpc_cidr
}

output "subnet_ids" {
  description = "IDs of the subnets, by subnet key (for an existing VPC the keys of `existing_subnet_ids`)"
  value       = local.subnet_ids
}

output "vpc_endpoint_ids" {
  description = "IDs of the VPC endpoints by service key"
  value       = module.vpc_endpoints.endpoint_ids
}
