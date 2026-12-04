locals {
  # With existing_vpc_id the VPC and its subnets are read, not created.
  existing   = var.existing_vpc_id != null || var.existing_subnet_ids != null
  create_igw = !local.existing && var.create_internet_gateway
  subnets    = local.existing ? {} : coalesce(var.subnets, {})

  vpc_id   = var.existing_vpc_id != null ? data.aws_vpc.existing[0].id : try(aws_vpc.main[0].id, null)
  vpc_cidr = var.existing_vpc_id != null ? data.aws_vpc.existing[0].cidr_block : try(aws_vpc.main[0].cidr_block, null)
  # merge, not a conditional: one side is always empty, and the output keeps the object type of the earlier
  # releases (a conditional converts it to a map, which a plan of an applied stack reports as a changed output).
  subnet_ids = merge(
    { for key, subnet in data.aws_subnet.existing : key => subnet.id },
    { for key, subnet in aws_subnet.main : key => subnet.id },
  )
}

data "aws_vpc" "existing" {
  count = var.existing_vpc_id != null ? 1 : 0

  id = var.existing_vpc_id
}

data "aws_subnet" "existing" {
  for_each = local.existing ? coalesce(var.existing_subnet_ids, {}) : {}

  id = each.value

  lifecycle {
    postcondition {
      condition     = var.existing_vpc_id == null || self.vpc_id == var.existing_vpc_id
      error_message = "Subnet ${each.key} (${each.value}) is not in the VPC existing_vpc_id."
    }
  }
}

resource "aws_vpc" "main" {
  count = local.existing ? 0 : 1

  cidr_block = var.vpc_cidr

  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.environment}-vpc"
  }
}


resource "aws_subnet" "main" {
  for_each = local.subnets

  vpc_id            = aws_vpc.main[0].id
  cidr_block        = each.value.cidr_block
  availability_zone = each.value.availability_zone

  tags = {
    Name = "${var.environment}-subnet-${each.key}"
  }

  lifecycle {
    precondition {
      condition     = var.create_internet_gateway || !each.value.public
      error_message = "Subnet ${each.key} is public, but create_internet_gateway is false: set public = false on every subnet."
    }
  }
}


resource "aws_internet_gateway" "main" {
  count = local.create_igw ? 1 : 0

  vpc_id = aws_vpc.main[0].id

  tags = {
    Name = "${var.environment}-igw"
  }
}

resource "aws_route_table" "public" {
  count = local.create_igw ? 1 : 0

  vpc_id = aws_vpc.main[0].id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main[0].id
  }

  tags = {
    Name = "${var.environment}-public"
  }
}

# Subnets with public = false get no Internet route: an isolated installation reaches only the VPC.
resource "aws_route_table_association" "public" {
  for_each = local.create_igw ? { for key, subnet in aws_subnet.main : key => subnet if local.subnets[key].public } : {}

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public[0].id
}

# Private-network profile: VPC endpoints for nodes without Internet access. One interface subnet per
# availability zone (an endpoint takes at most one), gateway routes in the main and the public route table
# (the latter only when the Internet gateway is created). An existing VPC gets no endpoints: its owner creates them.
locals {
  endpoint_subnets = {
    for az in distinct([for s in values(local.subnets) : s.availability_zone]) :
    az => [for k, s in local.subnets : aws_subnet.main[k].id if s.availability_zone == az][0]
  }
}

module "vpc_endpoints" {
  source = "./modules/vpc-endpoints"

  name            = var.environment
  region          = var.region
  vpc_id          = local.vpc_id
  vpc_cidr        = local.vpc_cidr
  subnet_ids      = values(local.endpoint_subnets)
  route_table_ids = local.existing ? [] : concat([aws_vpc.main[0].main_route_table_id], aws_route_table.public[*].id)
  endpoints       = var.vpc_endpoints
}
