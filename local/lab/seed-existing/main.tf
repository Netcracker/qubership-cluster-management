# What the owner of an AWS account (customer IT) hands over for the stack customer1-aws-staging-existing: a VPC with two
# subnets, security groups for the nodes and for Nexus, a node role, an EKS cluster without node groups with its OIDC
# provider and an IRSA role for the EBS CSI driver, and a KMS key. Applied by `task lab:seed:existing`, which writes the
# outputs to .local-runtime/seed-existing.env (QCM_SEED_*) for the stack; removed by `task lab:unseed:existing`.
# Lab fixture, not a module of the product: nothing here is created by the components in existing mode.

locals {
  assume_service = { for s in ["eks", "ec2"] : s => jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "${s}.amazonaws.com" }, Action = "sts:AssumeRole" }]
  }) }

  subnets = {
    a = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 1), availability_zone = "${var.region}a" }
    b = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 2), availability_zone = "${var.region}b" }
  }
}

resource "aws_vpc" "seed" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.environment}-vpc" }
}

resource "aws_subnet" "seed" {
  for_each = local.subnets

  vpc_id            = aws_vpc.seed.id
  cidr_block        = each.value.cidr_block
  availability_zone = each.value.availability_zone

  tags = { Name = "${var.environment}-${each.key}" }
}

resource "aws_security_group" "nodes" {
  name        = "${var.environment}-nodes"
  description = "Additional security group of the nodes"
  vpc_id      = aws_vpc.seed.id
}

resource "aws_vpc_security_group_egress_rule" "nodes" {
  security_group_id = aws_security_group.nodes.id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"
}

resource "aws_security_group" "nexus" {
  name        = "${var.environment}-nexus"
  description = "Security group of the Nexus VM"
  vpc_id      = aws_vpc.seed.id
}

resource "aws_vpc_security_group_egress_rule" "nexus" {
  security_group_id = aws_security_group.nexus.id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"
}

# Floci publishes the port of an instance to the host from this rule, and the readiness check of the Nexus component
# reaches it there.
resource "aws_vpc_security_group_ingress_rule" "nexus" {
  security_group_id = aws_security_group.nexus.id

  ip_protocol = "tcp"
  from_port   = 8081
  to_port     = 8081
  cidr_ipv4   = "0.0.0.0/0"
}

resource "aws_kms_key" "seed" {
  description         = "${var.environment} secrets and volumes"
  enable_key_rotation = true
}

resource "aws_iam_role" "cluster" {
  name               = "${var.environment}-eks-cluster"
  assume_role_policy = local.assume_service["eks"]
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role" "nodes" {
  name               = "${var.environment}-eks-nodes"
  assume_role_policy = local.assume_service["ec2"]
}

resource "aws_iam_role_policy_attachment" "nodes" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
  ])

  role       = aws_iam_role.nodes.name
  policy_arn = each.value
}

# The cluster has no node groups: the stack adds them (plan only in the lab) or the owner does.
resource "aws_eks_cluster" "seed" {
  name     = "${var.environment}-eks"
  role_arn = aws_iam_role.cluster.arn

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  vpc_config {
    subnet_ids              = [for s in aws_subnet.seed : s.id]
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = ["0.0.0.0/0"]
  }

  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.seed.arn
    }
  }

  depends_on = [aws_iam_role_policy_attachment.cluster]
}

# The provider of the cluster belongs to its owner; the stack reads it by the issuer URL.
resource "aws_iam_openid_connect_provider" "seed" {
  url            = aws_eks_cluster.seed.identity[0].oidc[0].issuer
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "ebs_csi" {
  name = "${var.environment}-ebs-csi"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.seed.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${replace(aws_eks_cluster.seed.identity[0].oidc[0].issuer, "https://", "")}:sub" = "system:serviceaccount:kube-system:ebs-csi-controller-sa"
          "${replace(aws_eks_cluster.seed.identity[0].oidc[0].issuer, "https://", "")}:aud" = "sts.amazonaws.com"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}
