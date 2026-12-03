variable "cloud" {
  description = "Cloud identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment name; the names of the created resources start with it"
  type        = string
}

variable "tenant" {
  description = "Customer identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "IPv4 address range for the VPC; required when the VPC is created, not used with `existing_vpc_id`"
  type        = string
  default     = null
}

variable "stage" {
  description = "Stage name, passed by Atmos from the stack context"
  type        = string
}

variable "subnets" {
  description = "VPC subnets; required when the VPC is created, not used with `existing_vpc_id`"
  type = map(object({
    cidr_block        = string
    availability_zone = string
    public            = optional(bool, true)
  }))
  default = null
}

variable "region" {
  description = "AWS region of the resources"
  type        = string
  default     = "us-east-1"
}

variable "local_endpoint" {
  description = "Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain"
  type        = string
  default     = null
}

variable "vpc_endpoints" {
  description = "VPC endpoints of the private-network profile by service key, for example `{ \"ecr.api\" = {}, s3 = { type = \"Gateway\" } }`; empty (default): none"
  type = map(object({
    type                = optional(string, "Interface")
    service_name        = optional(string)
    private_dns_enabled = optional(bool, true)
    policy              = optional(string)
  }))
  default = {}
}

variable "existing_vpc_id" {
  description = "ID of a VPC created by someone else (for example the customer IT). Set together with `existing_subnet_ids`: the component then reads them and creates no VPC, subnets, Internet gateway or route tables, and the outputs keep their shape. Set at installation. Setting it on an applied stack that created the VPC plans its deletion; run `task test:upgrade-plan STRICT=true` first."
  type        = string
  default     = null

  validation {
    condition     = var.existing_vpc_id == null || can(regex("^vpc-[0-9a-f]+$", var.existing_vpc_id))
    error_message = "existing_vpc_id must be null or a VPC ID like vpc-0123456789abcdef0; an empty string is not accepted."
  }
}

variable "existing_subnet_ids" {
  description = "Subnet IDs of the existing VPC by subnet key; the keys are the ones the other components use (`subnet_ids.a`, ...). Set together with `existing_vpc_id`. Set at installation. Setting it on an applied stack that created these subnets plans their deletion; run `task test:upgrade-plan STRICT=true` first."
  type        = map(string)
  default     = null

  validation {
    condition = var.existing_subnet_ids == null || (
      length(var.existing_subnet_ids) > 0 &&
      alltrue([for id in values(var.existing_subnet_ids) : can(regex("^subnet-[0-9a-f]+$", id))])
    )
    error_message = "existing_subnet_ids must be null or a non-empty map of subnet IDs like subnet-0123456789abcdef0; empty strings are not accepted."
  }
}

variable "create_internet_gateway" {
  description = "Create the Internet gateway and the public route table. false: neither exists, so every subnet must have public = false. Ignored with `existing_vpc_id`. Setting it to false on an applied stack plans the deletion of the gateway and the public route table; run `task test:upgrade-plan STRICT=true` first."
  type        = bool
  default     = true
}
