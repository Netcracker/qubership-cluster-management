mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
}

variables {
  environment = "t-s"
  repositories = {
    "apps/web" = {}
    "apps/job" = { pull_principals = ["arn:aws:iam::000000000000:role/ci"], image_tag_mutability = "MUTABLE" }
  }
}

run "defaults" {
  assert {
    condition     = aws_ecr_repository.this["apps/web"].image_tag_mutability == "IMMUTABLE" && one(aws_ecr_repository.this["apps/web"].image_scanning_configuration).scan_on_push
    error_message = "Tags are immutable and images scanned on push by default"
  }

  assert {
    condition     = length(aws_ecr_lifecycle_policy.this) == 2 && length(jsondecode(aws_ecr_lifecycle_policy.this["apps/web"].policy).rules) == 2
    error_message = "Every repository gets the two lifecycle rules"
  }

  assert {
    condition     = keys(aws_ecr_repository_policy.this) == ["apps/job"]
    error_message = "Only a repository with pull principals gets a policy"
  }

  assert {
    condition     = length(aws_ecr_registry_scanning_configuration.this) == 0 && length(aws_ecr_replication_configuration.this) == 0
    error_message = "No registry-wide scanning or replication by default"
  }
}

run "registry" {
  variables {
    scan_type           = "ENHANCED"
    replication_regions = ["eu-west-1"]
  }

  assert {
    condition     = one(aws_ecr_registry_scanning_configuration.this[0].rule).scan_frequency == "CONTINUOUS_SCAN"
    error_message = "Enhanced scanning scans continuously"
  }

  assert {
    condition     = length(aws_ecr_replication_configuration.this) == 1
    error_message = "Replication follows replication_regions"
  }
}

run "bad_mutability" {
  command = plan

  variables {
    repositories = { r = { image_tag_mutability = "SOMETIMES" } }
  }

  expect_failures = [var.repositories]
}
