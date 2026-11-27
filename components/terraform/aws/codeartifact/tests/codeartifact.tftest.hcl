mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:000000000000:key/k", key_id = "k" }
  }
}

variables {
  environment = "t-s"
  repositories = {
    npm-store = { external_connection = "public:npmjs" }
    npm       = { upstreams = ["npm-store"] }
  }
}

run "defaults" {
  assert {
    condition     = aws_kms_key.domain.enable_key_rotation && aws_kms_key.domain.deletion_window_in_days == 30
    error_message = "The domain key rotates and keeps the longest deletion window"
  }

  assert {
    condition     = keys(aws_codeartifact_repository.base) == ["npm-store"] && keys(aws_codeartifact_repository.chained) == ["npm"]
    error_message = "A repository with upstreams is created after the repositories it names"
  }

  assert {
    condition     = length(aws_codeartifact_domain_permissions_policy.read) == 0
    error_message = "No domain policy without read principals"
  }
}

run "read_principals" {
  variables {
    read_principals = ["arn:aws:iam::000000000000:role/ci"]
  }

  assert {
    condition     = length(aws_codeartifact_domain_permissions_policy.read) == 1
    error_message = "Read principals get a domain policy"
  }
}

run "chained_upstream" {
  command = plan

  variables {
    repositories = {
      a = {}
      b = { upstreams = ["a"] }
      c = { upstreams = ["b"] }
    }
  }

  expect_failures = [var.repositories]
}
