mock_provider "aws" {}

variables {
  tenant        = "t"
  stage         = "s"
  environment   = "t-s"
  vpc_id        = "vpc-1"
  subnet_id     = "subnet-a"
  ami_id        = "ami-1"
  instance_type = "t3.large"
  nexus_version = "3.70.1-02"
}

run "default_own_group" {
  command = plan

  assert {
    condition = (
      length(aws_security_group.nexus) == 1 &&
      length(aws_vpc_security_group_egress_rule.outbound) == 1 &&
      jsonencode(keys(aws_vpc_security_group_ingress_rule.nexus_http)) == jsonencode(["0.0.0.0/0"]) &&
      aws_vpc_security_group_ingress_rule.nexus_http["0.0.0.0/0"].cidr_ipv4 == "0.0.0.0/0" &&
      aws_vpc_security_group_ingress_rule.nexus_http["0.0.0.0/0"].from_port == 8081
    )
    error_message = "By default Nexus keeps its own security group, the egress rule and one port 8081 rule open to 0.0.0.0/0"
  }
}

run "two_cidrs" {
  command = plan

  variables {
    allowed_cidrs = ["10.0.0.0/16", "192.168.0.0/24"]
  }

  assert {
    condition     = jsonencode(sort(keys(aws_vpc_security_group_ingress_rule.nexus_http))) == jsonencode(["10.0.0.0/16", "192.168.0.0/24"])
    error_message = "allowed_cidrs gives one rule per CIDR"
  }
}

run "existing_groups" {
  command = plan

  variables {
    security_group_ids = ["sg-0abc123"]
  }

  assert {
    condition = (
      length(aws_security_group.nexus) == 0 &&
      length(aws_vpc_security_group_egress_rule.outbound) == 0 &&
      length(aws_vpc_security_group_ingress_rule.nexus_http) == 0
    )
    error_message = "security_group_ids creates no security group and no rule"
  }

  assert {
    condition     = jsonencode(tolist(aws_instance.nexus.vpc_security_group_ids)) == jsonencode(["sg-0abc123"])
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

run "malformed_id" {
  command = plan
  variables {
    security_group_ids = ["subnet-123"]
  }
  expect_failures = [var.security_group_ids]
}

run "bad_cidr" {
  command = plan
  variables {
    allowed_cidrs = ["10.0.0.0"]
  }
  expect_failures = [var.allowed_cidrs]
}

run "ipv6_cidr" {
  command = plan
  variables {
    allowed_cidrs = ["fd00::/8"]
  }
  expect_failures = [var.allowed_cidrs]
}
