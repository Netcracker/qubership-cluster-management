variable "cloud" {
  description = "Cloud identifier supplied by Atmos as deployment context"
  type        = string
  default     = null
}

variable "tenant" {
  type = string
}

variable "stage" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "ami_id" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "nexus_version" {
  type = string
}
variable "nexus_archive_mirror" {
  description = "Local lab only (ignored without local_endpoint): directory URL that serves the Nexus archive instead of download.sonatype.com. The SHA-256 is still read from Sonatype and checked."
  type        = string
  default     = null
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "local_endpoint" {
  description = "Floci endpoint; null uses the real AWS APIs and normal credential chain"
  type        = string
  default     = null
}

variable "nexus_wait_for_ready" {
  description = "Wait for Nexus readiness during OpenTofu apply"
  type        = bool
  default     = false
}

variable "nexus_readiness_url" {
  description = "Full Nexus writable-status endpoint URL"
  type        = string
  default     = null
}
