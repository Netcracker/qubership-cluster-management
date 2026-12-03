mock_provider "aws" {}

variables {
  environment    = "t-s"
  name           = "nodes"
  vpc_id         = "vpc-1"
  subnet_ids     = { a = "subnet-a" }
  ami_id         = "ami-1"
  ssh_public_key = "ssh-ed25519 AAAA"
  ports          = [22, 6443]
  allowed_cidrs  = ["10.0.0.0/16"]
  vms = {
    cp-1 = { roles = ["control-plane"], instance_type = "m5.large", subnet = "a" }
  }
}

run "default_own_group" {
  command = plan

  assert {
    condition = (
      length(aws_security_group.main) == 1 &&
      length(aws_vpc_security_group_egress_rule.outbound) == 1 &&
      length(aws_vpc_security_group_ingress_rule.internal) == 1 &&
      jsonencode(sort(keys(aws_vpc_security_group_ingress_rule.ports))) == jsonencode(["22-10.0.0.0/16", "6443-10.0.0.0/16"])
    )
    error_message = "By default the group keeps its own security group, the egress and internal rules and one rule per port and CIDR"
  }
}

run "existing_groups" {
  command = plan

  variables {
    security_group_ids = ["sg-0abc123", "sg-0def456"]
  }

  assert {
    condition = (
      length(aws_security_group.main) == 0 &&
      length(aws_vpc_security_group_egress_rule.outbound) == 0 &&
      length(aws_vpc_security_group_ingress_rule.internal) == 0 &&
      length(aws_vpc_security_group_ingress_rule.ports) == 0
    )
    error_message = "security_group_ids creates no security group and no rule"
  }

  assert {
    condition     = jsonencode(sort(tolist(aws_instance.vm["cp-1"].vpc_security_group_ids))) == jsonencode(["sg-0abc123", "sg-0def456"])
    error_message = "The instance gets exactly the given security groups"
  }
}

run "empty_string_id" {
  command = plan
  variables {
    security_group_ids = [""]
  }
  expect_failures = [var.security_group_ids]
}

run "empty_list" {
  command = plan
  variables {
    security_group_ids = []
  }
  expect_failures = [var.security_group_ids]
}

run "malformed_id" {
  command = plan
  variables {
    security_group_ids = ["sg-0abc123", "vpc-123"]
  }
  expect_failures = [var.security_group_ids]
}
