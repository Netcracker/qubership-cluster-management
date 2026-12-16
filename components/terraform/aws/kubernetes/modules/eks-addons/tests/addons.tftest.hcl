mock_provider "aws" {}

variables {
  cluster_name = "t-s-eks"
  addons = {
    vpc-cni = { configuration_values = { env = { ENABLE_PREFIX_DELEGATION = "true" } } }
    coredns = {}
  }
}

run "configuration_is_json" {
  command = plan
  assert {
    condition     = jsondecode(aws_eks_addon.this["vpc-cni"].configuration_values).env.ENABLE_PREFIX_DELEGATION == "true"
    error_message = "configuration values are not passed as JSON"
  }
  assert {
    condition     = aws_eks_addon.this["coredns"].resolve_conflicts_on_create == "OVERWRITE"
    error_message = "conflicts on create must be overwritten"
  }
}

run "csi_volumes_get_the_tags_and_the_settings_stay" {
  command = plan
  variables {
    addons = {
      aws-ebs-csi-driver = { configuration_values = { controller = { replicaCount = 3, extraVolumeTags = { team = "x", tenant = "other" } }, node = { logLevel = 4 } } }
    }
    ebs_volume_tags = { tenant = "t", qcm-run-id = "r-1" }
  }
  assert {
    condition = jsondecode(aws_eks_addon.this["aws-ebs-csi-driver"].configuration_values) == {
      controller = { replicaCount = 3, extraVolumeTags = { team = "x", tenant = "t", qcm-run-id = "r-1" } }
      node       = { logLevel = 4 }
    }
    error_message = "The tags must be added to the settings of the stack, and win over a tag of the same name"
  }
}

run "csi_driver_without_settings" {
  command = plan
  variables {
    addons          = { aws-ebs-csi-driver = {}, coredns = {} }
    ebs_volume_tags = { tenant = "t" }
  }
  assert {
    condition     = jsondecode(aws_eks_addon.this["aws-ebs-csi-driver"].configuration_values) == { controller = { extraVolumeTags = { tenant = "t" } } }
    error_message = "An add-on without settings must get the volume tags"
  }
  assert {
    condition     = !contains(keys(local.ebs_csi_values), "coredns") && local.configuration_values["coredns"] == null
    error_message = "Only the CSI driver add-on gets volume tags"
  }
}
