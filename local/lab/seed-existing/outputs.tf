# Each output becomes QCM_SEED_<NAME> (upper case) in .local-runtime/seed-existing.env; the stack
# stacks/customers/customer1/aws/staging-existing.yaml reads them and lab:assert:existing compares the state with them.
output "vpc_id" {
  description = "Existing VPC"
  value       = aws_vpc.seed.id
}

output "subnet_a_id" {
  description = "Existing subnet with the key a"
  value       = aws_subnet.seed["a"].id
}

output "subnet_b_id" {
  description = "Existing subnet with the key b"
  value       = aws_subnet.seed["b"].id
}

output "node_security_group_id" {
  description = "Security group for the nodes"
  value       = aws_security_group.nodes.id
}

output "nexus_security_group_id" {
  description = "Security group of the Nexus VM"
  value       = aws_security_group.nexus.id
}

output "node_role_arn" {
  description = "IAM role of the nodes"
  value       = aws_iam_role.nodes.arn
}

output "ebs_csi_role_arn" {
  description = "IRSA role of the EBS CSI driver, trusted by the OIDC provider of the cluster"
  value       = aws_iam_role.ebs_csi.arn
}

output "kms_key_arn" {
  description = "KMS key for the volumes of the nodes"
  value       = aws_kms_key.seed.arn
}

output "cluster_name" {
  description = "Existing EKS cluster, without node groups"
  value       = aws_eks_cluster.seed.name
}
