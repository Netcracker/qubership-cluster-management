variable "environment" {
  description = "Name prefix of the seed resources; `task lab:seed:existing` passes customer1-staging-existing with the lab suffix"
  type        = string
}

variable "vpc_cidr" {
  description = "IPv4 address range of the seed VPC; the two subnets are its second and third /24 blocks"
  type        = string
}

variable "region" {
  description = "AWS region of the resources"
  type        = string
  default     = "us-east-1"
}

variable "local_endpoint" {
  description = "Floci endpoint of the lab environment"
  type        = string
}
