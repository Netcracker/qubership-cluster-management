# An existing cluster (existing_cluster_name) is read, not created or changed; the rest of the component takes its
# values from local.cluster either way.
data "aws_eks_cluster" "existing" {
  count = local.create_cluster ? 0 : 1

  name = var.existing_cluster_name

  lifecycle {
    postcondition {
      condition     = length(local.access_entries) == 0 || contains(self.access_config[*].authentication_mode, "API") || contains(self.access_config[*].authentication_mode, "API_AND_CONFIG_MAP")
      error_message = "access_entries need a cluster whose authentication mode includes API (API or API_AND_CONFIG_MAP). This cluster uses CONFIG_MAP: its owner must create the access entries, or enable API authentication, and the stack must not set access_entries."
    }

    postcondition {
      condition     = !var.irsa_enabled || var.create_irsa_roles || alltrue([for k in keys(var.irsa_roles) : contains(keys(var.irsa_role_arns), k)])
      error_message = "With existing_cluster_name every key of irsa_roles must also be a key of irsa_role_arns (the roles are created by the owner of the cluster). Set create_irsa_roles = true only if this stack may create IAM roles."
    }

    postcondition {
      condition     = length(var.node_groups) == 0 || var.node_role_arn != null || var.create_node_role
      error_message = "With existing_cluster_name and node_groups, set node_role_arn (the node role of the cluster owner). Set create_node_role = true only if this stack may create IAM roles."
    }
  }
}

locals {
  create_cluster = var.existing_cluster_name == null

  cluster = {
    name              = local.create_cluster ? aws_eks_cluster.main[0].name : data.aws_eks_cluster.existing[0].name
    version           = local.create_cluster ? aws_eks_cluster.main[0].version : data.aws_eks_cluster.existing[0].version
    endpoint          = local.create_cluster ? aws_eks_cluster.main[0].endpoint : data.aws_eks_cluster.existing[0].endpoint
    ca_data           = local.create_cluster ? aws_eks_cluster.main[0].certificate_authority[0].data : data.aws_eks_cluster.existing[0].certificate_authority[0].data
    oidc_issuer       = local.create_cluster ? aws_eks_cluster.main[0].identity[0].oidc[0].issuer : data.aws_eks_cluster.existing[0].identity[0].oidc[0].issuer
    service_cidr      = local.create_cluster ? try(aws_eks_cluster.main[0].kubernetes_network_config[0].service_ipv4_cidr, var.service_cidr) : try(data.aws_eks_cluster.existing[0].kubernetes_network_config[0].service_ipv4_cidr, var.service_cidr)
    vpc_id            = local.create_cluster ? aws_eks_cluster.main[0].vpc_config[0].vpc_id : data.aws_eks_cluster.existing[0].vpc_config[0].vpc_id
    security_group_id = local.create_cluster ? aws_eks_cluster.main[0].vpc_config[0].cluster_security_group_id : data.aws_eks_cluster.existing[0].vpc_config[0].cluster_security_group_id
  }
}

resource "aws_eks_cluster" "main" {
  count = local.create_cluster ? 1 : 0

  name     = "${var.environment}-eks"
  role_arn = aws_iam_role.cluster[0].arn
  version  = var.kubernetes_version

  # Access entries instead of the aws-auth ConfigMap (decision of 2026-11-27). EKS moves an existing cluster only
  # CONFIG_MAP -> API_AND_CONFIG_MAP -> API, one apply each (docs/deployment.md). The creator keeps its admin entry:
  # changing bootstrap_cluster_creator_admin_permissions would replace the cluster.
  access_config {
    authentication_mode                         = var.authentication_mode
    bootstrap_cluster_creator_admin_permissions = true
  }

  vpc_config {
    subnet_ids = values(var.subnet_ids)

    # Closed by default: the public endpoint exists only for the CIDRs of public_access_cidrs.
    endpoint_private_access = true
    endpoint_public_access  = length(var.public_access_cidrs) > 0
    public_access_cidrs     = length(var.public_access_cidrs) > 0 ? var.public_access_cidrs : null
  }

  # Kubernetes secrets are encrypted in etcd with a customer-managed key (kms.tf).
  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.secrets[0].arn
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.cluster
  ]

}
