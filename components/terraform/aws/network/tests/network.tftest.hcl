mock_provider "aws" {
  mock_data "aws_vpc" {
    defaults = { cidr_block = "10.99.0.0/16" }
  }
  mock_data "aws_subnet" {
    defaults = { vpc_id = "vpc-0abc123" }
  }
}

variables {
  environment = "t-s"
  stage       = "s"
  vpc_cidr    = "10.40.0.0/16"
  subnets = {
    a = { cidr_block = "10.40.1.0/24", availability_zone = "us-east-1a" }
    b = { cidr_block = "10.40.2.0/24", availability_zone = "us-east-1b" }
  }
}

# Every new input at its default: the resource set of the stack before existing mode and create_internet_gateway.
run "defaults" {
  assert {
    condition = length(aws_vpc.main) == 1 && length(aws_internet_gateway.main) == 1 && length(aws_route_table.public) == 1 && (
      toset(keys(aws_subnet.main)) == toset(["a", "b"]) && toset(keys(aws_route_table_association.public)) == toset(["a", "b"])
    )
    error_message = "Full mode must create the VPC, both subnets, the Internet gateway, the public route table and both associations"
  }

  assert {
    condition     = length(data.aws_vpc.existing) == 0 && length(data.aws_subnet.existing) == 0
    error_message = "Full mode reads no data sources"
  }

  assert {
    condition     = toset(keys(output.subnet_ids)) == toset(["a", "b"]) && output.vpc_cidr == "10.40.0.0/16"
    error_message = "Unexpected outputs in full mode: ${jsonencode(output.subnet_ids)}"
  }
}

run "existing_vpc" {
  variables {
    vpc_cidr            = null
    subnets             = null
    existing_vpc_id     = "vpc-0abc123"
    existing_subnet_ids = { a = "subnet-0aaa", b = "subnet-0bbb" }
  }

  assert {
    condition = length(aws_vpc.main) == 0 && length(aws_subnet.main) == 0 && length(aws_internet_gateway.main) == 0 && (
      length(aws_route_table.public) == 0 && length(aws_route_table_association.public) == 0
    )
    error_message = "An existing VPC must not get any VPC, subnet, gateway or route table"
  }

  assert {
    condition     = output.vpc_id == "vpc-0abc123" && output.vpc_cidr == "10.99.0.0/16"
    error_message = "vpc_id and the primary CIDR come from the data source: ${output.vpc_id} ${output.vpc_cidr}"
  }

  assert {
    condition     = jsonencode(output.subnet_ids) == jsonencode({ a = "subnet-0aaa", b = "subnet-0bbb" }) && length(output.vpc_endpoint_ids) == 0
    error_message = "subnet_ids keeps the keys of existing_subnet_ids: ${jsonencode(output.subnet_ids)}"
  }
}

# create_internet_gateway is ignored in existing mode.
run "existing_vpc_ignores_gateway_flag" {
  variables {
    vpc_cidr                = null
    subnets                 = null
    existing_vpc_id         = "vpc-0abc123"
    existing_subnet_ids     = { a = "subnet-0aaa" }
    create_internet_gateway = true
  }

  assert {
    condition     = length(aws_internet_gateway.main) == 0 && length(aws_route_table.public) == 0
    error_message = "The Internet gateway is never created in an existing VPC"
  }
}

run "private_without_gateway" {
  variables {
    create_internet_gateway = false
    subnets = {
      a = { cidr_block = "10.40.1.0/24", availability_zone = "us-east-1a", public = false }
      b = { cidr_block = "10.40.2.0/24", availability_zone = "us-east-1b", public = false }
    }
    vpc_endpoints = {
      "ecr.api" = {}
      s3        = { type = "Gateway" }
    }
  }

  assert {
    condition = length(aws_vpc.main) == 1 && length(aws_subnet.main) == 2 && length(aws_internet_gateway.main) == 0 && (
      length(aws_route_table.public) == 0 && length(aws_route_table_association.public) == 0
    )
    error_message = "Without the Internet gateway there is no gateway, public route table or association"
  }

  assert {
    condition     = length(output.vpc_endpoint_ids) == 2
    error_message = "Endpoints are still created, with the main route table only"
  }
}

run "empty_vpc_id" {
  command = plan
  variables {
    existing_vpc_id     = ""
    existing_subnet_ids = { a = "subnet-0aaa" }
  }
  expect_failures = [var.existing_vpc_id]
}

run "empty_subnet_id" {
  command = plan
  variables {
    existing_vpc_id     = "vpc-0abc123"
    existing_subnet_ids = { a = "" }
  }
  expect_failures = [var.existing_subnet_ids]
}

run "empty_subnet_map" {
  command = plan
  variables {
    existing_vpc_id     = "vpc-0abc123"
    existing_subnet_ids = {}
  }
  expect_failures = [var.existing_subnet_ids]
}

run "only_vpc_id" {
  command = plan
  variables {
    vpc_cidr        = null
    subnets         = null
    existing_vpc_id = "vpc-0abc123"
  }
  expect_failures = [output.vpc_id]
}

run "only_subnet_ids" {
  command = plan
  variables {
    vpc_cidr            = null
    subnets             = null
    existing_subnet_ids = { a = "subnet-0aaa" }
  }
  expect_failures = [output.vpc_id]
}

run "endpoints_in_existing_vpc" {
  command = plan
  variables {
    vpc_cidr            = null
    subnets             = null
    existing_vpc_id     = "vpc-0abc123"
    existing_subnet_ids = { a = "subnet-0aaa" }
    vpc_endpoints       = { s3 = { type = "Gateway" } }
  }
  expect_failures = [output.vpc_id]
}

run "gateway_off_with_public_subnet" {
  command = plan
  variables {
    create_internet_gateway = false
  }
  expect_failures = [aws_subnet.main]
}

run "full_mode_without_cidr" {
  command = plan
  variables {
    vpc_cidr = null
  }
  expect_failures = [output.vpc_id]
}

run "subnet_of_another_vpc" {
  command = plan
  variables {
    vpc_cidr            = null
    subnets             = null
    existing_vpc_id     = "vpc-0def456"
    existing_subnet_ids = { a = "subnet-0aaa" }
  }
  expect_failures = [data.aws_subnet.existing]
}
