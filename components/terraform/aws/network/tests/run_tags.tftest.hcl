# The contract of run_tags in cost_tags.tf, tested once: task lint:copies keeps the file the same in every cloud module.
mock_provider "aws" {}

variables {
  tenant      = "t"
  stage       = "s"
  environment = "T.S"
  cloud       = "aws"
  vpc_cidr    = "10.40.0.0/16"
  subnets     = { a = { cidr_block = "10.40.1.0/24", availability_zone = "us-east-1a" } }
  cost_tags   = { cost-center = "cc-1", managed-by = "someone" }
  run_tags    = {} # whatever TF_VAR_run_tags holds in this shell
}

run "a_permanent_stack_gets_no_run_tags_and_no_resource" {
  command = plan
  assert {
    condition = length(terraform_data.run) == 0 && tomap(local.cost_tags) == tomap({
      tenant = "t", stage = "s", environment = "t-s", cloud = "aws", managed-by = "qubership-cluster-management", cost-center = "cc-1"
    })
    error_message = "An empty run_tags must change neither the tags nor the resources"
  }
}

run "half_a_set_is_refused" {
  command         = plan
  expect_failures = [var.run_tags]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly" }
  }
}

run "a_fifth_key_is_refused" {
  command         = plan
  expect_failures = [var.run_tags]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400", x = "y" }
  }
}

run "an_unknown_flow_is_refused" {
  command         = plan
  expect_failures = [var.run_tags]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "weekly", qcm-expires-at = "1797329400" }
  }
}

run "an_iso_expiry_is_refused" {
  command         = plan
  expect_failures = [var.run_tags]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "2026-12-15T10:10:00Z" }
  }
}

run "an_empty_owner_is_refused" {
  command         = plan
  expect_failures = [var.run_tags]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "", qcm-flow = "dev", qcm-expires-at = "1797329400" }
  }
}

# A stack file could otherwise mark a permanent environment as expired.
run "cost_tags_cannot_carry_a_run_tag" {
  command         = plan
  expect_failures = [var.cost_tags]
  variables {
    cost_tags = { qcm-expires-at = "1797329400" }
  }
}

run "the_first_apply_sets_the_tags" {
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
  assert {
    condition     = local.cost_tags["qcm-run-id"] == "r-1" && local.cost_tags["qcm-expires-at"] == "1797329400" && local.cost_tags["cost-center"] == "cc-1" && length(local.cost_tags) == 10
    error_message = "The run tags must come on top of the cost-allocation tags"
  }
}

run "a_moved_expiry_fails_the_plan" {
  command         = plan
  expect_failures = [terraform_data.run]
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797339400" }
  }
}

run "another_run_on_the_same_state_fails_the_plan" {
  command         = plan
  expect_failures = [terraform_data.run]
  variables {
    run_tags = { qcm-run-id = "r-2", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
}

run "the_same_values_pass_again" {
  command = plan
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
  assert {
    condition     = terraform_data.run[0].output["qcm-run-id"] == "r-1"
    error_message = "The state must keep the run tags of the first apply"
  }
}
