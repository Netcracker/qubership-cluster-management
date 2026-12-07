# The cluster and its role, key and policy exist only when the stack creates the cluster (existing_cluster_name unset).
moved {
  from = aws_eks_cluster.main
  to   = aws_eks_cluster.main[0]
}

moved {
  from = aws_iam_role.cluster
  to   = aws_iam_role.cluster[0]
}

moved {
  from = aws_iam_role_policy_attachment.cluster
  to   = aws_iam_role_policy_attachment.cluster[0]
}

moved {
  from = aws_kms_key.secrets
  to   = aws_kms_key.secrets[0]
}

moved {
  from = aws_kms_alias.secrets
  to   = aws_kms_alias.secrets[0]
}

moved {
  from = aws_iam_role_policy.cluster_secrets_key
  to   = aws_iam_role_policy.cluster_secrets_key[0]
}
