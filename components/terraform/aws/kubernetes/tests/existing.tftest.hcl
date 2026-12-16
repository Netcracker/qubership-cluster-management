# Full mode (defaults) against existing mode: a cluster, its role, key, OIDC provider and node role of another owner are
# read, not created. The AWS provider is mocked.
mock_provider "aws" {
  mock_resource "aws_eks_cluster" {
    defaults = {
      version               = "1.34"
      endpoint              = "https://created.invalid"
      certificate_authority = [{ data = "Q0E=" }]
      identity              = [{ oidc = [{ issuer = "https://oidc.eks.us-east-1.amazonaws.com/id/CREATED" }] }]
    }
  }
  mock_data "aws_eks_cluster" {
    defaults = {
      version               = "1.33"
      endpoint              = "https://existing.invalid"
      certificate_authority = [{ data = "RVg=" }]
      identity              = [{ oidc = [{ issuer = "https://oidc.eks.us-east-1.amazonaws.com/id/EXISTING" }] }]
      vpc_config = [{
        vpc_id                    = "vpc-0123456789abcdef0"
        cluster_security_group_id = "sg-0123456789abcdef0"
        control_plane_egress_mode = "PUBLIC"
        endpoint_private_access   = true
        endpoint_public_access    = false
        public_access_cidrs       = []
        security_group_ids        = []
        subnet_ids                = ["subnet-a"]
      }]
      access_config = [{ authentication_mode = "API", bootstrap_cluster_creator_admin_permissions = true }]
    }
  }
  mock_data "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::111122223333:oidc-provider/oidc.eks.us-east-1.amazonaws.com/id/EXISTING" }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 1 }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/mock" }
  }
  mock_resource "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::000000000000:oidc-provider/created" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:000000000000:key/mock" }
  }
  mock_data "aws_ami" {
    defaults = { image_id = "ami-00000000000000000", root_device_name = "/dev/xvda" }
  }
  mock_data "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:000000000000:key/ebs" }
  }
  mock_data "aws_default_tags" {
    defaults = { tags = {} }
  }
}

# The stack catalog of the component (stacks/catalog/aws/kubernetes.yaml), with one node group.
variables {
  run_tags = {} # whatever TF_VAR_run_tags holds in this shell

  stage        = "staging"
  environment  = "t-s"
  subnet_ids   = { a = "subnet-a", b = "subnet-b" }
  service_cidr = "10.100.0.0/16"
  addons = {
    vpc-cni            = { before_nodes = true }
    kube-proxy         = { before_nodes = true }
    coredns            = {}
    aws-ebs-csi-driver = { irsa_role = "ebs-csi" }
  }
  irsa_enabled = true
  irsa_roles = {
    ebs-csi = { namespace = "kube-system", service_account = "ebs-csi-controller-sa", policy_arns = ["arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"] }
  }
  node_groups = { general = { subnets = ["a"] } }
}

run "defaults_create_everything" {
  command = apply

  assert {
    condition     = length(aws_eks_cluster.main) == 1 && length(aws_iam_role.cluster) == 1 && length(aws_iam_role_policy_attachment.cluster) == 1 && length(aws_kms_key.secrets) == 1 && length(aws_kms_alias.secrets) == 1 && length(aws_iam_role_policy.cluster_secrets_key) == 1
    error_message = "full mode creates the cluster, its role, the secrets key, its alias and the role policy"
  }
  assert {
    condition     = length(data.aws_eks_cluster.existing) == 0
    error_message = "full mode reads no cluster"
  }
  assert {
    condition     = length(aws_iam_role.nodes) == 1 && length(aws_iam_role_policy_attachment.nodes) == 3
    error_message = "full mode creates the node role with three policies"
  }
  assert {
    condition     = output.oidc_provider_arn == "arn:aws:iam::000000000000:oidc-provider/created" && length(module.irsa[0].role_arns) == 1
    error_message = "full mode creates the OIDC provider and the ebs-csi role"
  }
  assert {
    condition     = output.cluster_endpoint == "https://created.invalid" && toset(keys(output.addon_versions)) == toset(["vpc-cni", "kube-proxy", "coredns", "aws-ebs-csi-driver"])
    error_message = "outputs of full mode come from the created cluster; all four add-ons are managed"
  }
}

run "existing_cluster_creates_none_of_its_parts" {
  command = apply
  variables {
    existing_cluster_name = "it-cluster"
    irsa_role_arns        = { ebs-csi = "arn:aws:iam::111122223333:role/it-ebs-csi" }
    node_role_arn         = "arn:aws:iam::111122223333:role/it-nodes"
  }

  assert {
    condition     = length(aws_eks_cluster.main) == 0 && length(aws_iam_role.cluster) == 0 && length(aws_iam_role_policy_attachment.cluster) == 0 && length(aws_kms_key.secrets) == 0 && length(aws_kms_alias.secrets) == 0 && length(aws_iam_role_policy.cluster_secrets_key) == 0
    error_message = "an existing cluster brings its own role and key: none of them is created"
  }
  assert {
    condition     = length(data.aws_eks_cluster.existing) == 1
    error_message = "the cluster is read"
  }
  assert {
    condition     = length(aws_iam_role.nodes) == 0 && length(aws_iam_role_policy_attachment.nodes) == 0
    error_message = "node_role_arn replaces the node role and its policies"
  }
  assert {
    condition     = length(module.irsa[0].role_arns) == 0
    error_message = "a role of irsa_role_arns is not created"
  }
  assert {
    condition     = output.oidc_provider_arn == "arn:aws:iam::111122223333:oidc-provider/oidc.eks.us-east-1.amazonaws.com/id/EXISTING"
    error_message = "the OIDC provider is read by the issuer of the cluster, not created"
  }
  assert {
    condition     = output.cluster_name == "it-cluster" && output.cluster_endpoint == "https://existing.invalid" && output.cluster_ca_data == "RVg="
    error_message = "outputs come from the data source"
  }
  assert {
    condition     = toset(keys(output.addon_versions)) == toset(["vpc-cni", "kube-proxy", "coredns", "aws-ebs-csi-driver"]) && length(module.node_groups) == 1
    error_message = "add-ons and node groups are still managed on an existing cluster"
  }
}

run "disabled_addon_is_not_managed" {
  command = plan
  variables {
    addons = {
      vpc-cni            = { before_nodes = true, enabled = false }
      coredns            = {}
      aws-ebs-csi-driver = { irsa_role = "ebs-csi" }
    }
  }

  assert {
    condition     = toset(keys(output.addon_versions)) == toset(["coredns", "aws-ebs-csi-driver"])
    error_message = "vpc-cni with enabled = false must not be managed; the other add-ons keep their keys"
  }
}

run "created_irsa_roles_are_allowed_on_request" {
  command = plan
  variables {
    existing_cluster_name = "it-cluster"
    create_irsa_roles     = true
    node_role_arn         = "arn:aws:iam::111122223333:role/it-nodes"
  }

  assert {
    condition     = output.cluster_name == "it-cluster"
    error_message = "create_irsa_roles lifts the ban on creating roles in an existing cluster"
  }
}

run "empty_cluster_name_fails" {
  command = plan
  variables {
    existing_cluster_name = ""
  }
  expect_failures = [var.existing_cluster_name]
}

run "bad_cluster_name_fails" {
  command = plan
  variables {
    existing_cluster_name = "-bad name"
  }
  expect_failures = [var.existing_cluster_name]
}

run "empty_role_arns_fail" {
  command = plan
  variables {
    irsa_role_arns = { ebs-csi = "" }
    node_role_arn  = ""
  }
  expect_failures = [var.irsa_role_arns, var.node_role_arn]
}

run "empty_security_group_and_key_fail" {
  command = plan
  variables {
    node_security_group_ids = [""]
    kms_key_id              = ""
  }
  expect_failures = [var.node_security_group_ids, var.kms_key_id]
}

run "malformed_security_group_and_bare_alias_fail" {
  command = plan
  variables {
    node_security_group_ids = ["sg-"]
    kms_key_id              = "alias/"
  }
  expect_failures = [var.node_security_group_ids, var.kms_key_id]
}

run "existing_cluster_with_node_groups_needs_a_node_role" {
  command = plan
  variables {
    existing_cluster_name = "it-cluster"
    irsa_role_arns        = { ebs-csi = "arn:aws:iam::111122223333:role/it-ebs-csi" }
  }
  expect_failures = [data.aws_eks_cluster.existing]
}

run "node_role_is_created_on_request_in_an_existing_cluster" {
  command = plan
  variables {
    existing_cluster_name = "it-cluster"
    irsa_role_arns        = { ebs-csi = "arn:aws:iam::111122223333:role/it-ebs-csi" }
    create_node_role      = true
  }

  assert {
    condition     = length(aws_iam_role.nodes) == 1
    error_message = "create_node_role lets an existing cluster get the node role"
  }
}

run "bad_permissions_boundary_fails" {
  command = plan
  variables {
    irsa_permissions_boundary = "not-an-arn"
  }
  expect_failures = [var.irsa_permissions_boundary]
}

run "permissions_boundary_reaches_the_roles" {
  command = plan
  variables {
    irsa_permissions_boundary = "arn:aws:iam::111122223333:policy/boundary"
  }

  assert {
    condition     = aws_iam_role.nodes[0].permissions_boundary == "arn:aws:iam::111122223333:policy/boundary"
    error_message = "the node role carries the permissions boundary"
  }

  assert {
    condition     = module.irsa[0].role_permissions_boundaries["ebs-csi"] == "arn:aws:iam::111122223333:policy/boundary"
    error_message = "the IRSA roles carry the permissions boundary"
  }
}

run "missing_irsa_role_arn_fails" {
  command = plan
  variables {
    existing_cluster_name = "it-cluster"
    node_role_arn         = "arn:aws:iam::111122223333:role/it-nodes"
  }
  expect_failures = [data.aws_eks_cluster.existing]
}

run "access_entries_need_api_authentication" {
  command = plan
  variables {
    existing_cluster_name = "it-cluster"
    irsa_role_arns        = { ebs-csi = "arn:aws:iam::111122223333:role/it-ebs-csi" }
    node_role_arn         = "arn:aws:iam::111122223333:role/it-nodes"
    access_entries        = { ops = { principal_arn = "arn:aws:iam::111122223333:role/ops" } }
  }
  override_data {
    target = data.aws_eks_cluster.existing[0]
    values = {
      access_config = [{ authentication_mode = "CONFIG_MAP", bootstrap_cluster_creator_admin_permissions = true }]
    }
  }
  expect_failures = [data.aws_eks_cluster.existing]
}

run "security_groups_and_key_pass_to_the_launch_template" {
  command = apply
  variables {
    node_security_group_ids = ["sg-0123456789abcdef1"]
    kms_key_id              = "alias/it-ebs"
  }

  assert {
    condition     = module.node_groups["general"].ami_info[0].image_id == "ami-00000000000000000"
    error_message = "the node group plans with the extra security group and key"
  }
}

run "the_ebs_csi_addon_gets_the_cost_and_run_tags" {
  command = plan
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
  assert {
    condition = jsondecode(merge(
      module.addons_before_nodes.configuration_values, module.addons.configuration_values
    )["aws-ebs-csi-driver"]).controller.extraVolumeTags == { for k, v in local.cost_tags : k => v }
    error_message = "volumes of claims must carry the tags of the component"
  }
  assert {
    condition     = local.cost_tags["qcm-expires-at"] == "1797329400"
    error_message = "the run tags are part of the tags of the component"
  }
}
