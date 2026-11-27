variable "cloud" {
  description = "Cloud identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "stage" {
  description = "Stage name, passed by Atmos from the stack context"
  type        = string
}

variable "environment" {
  description = "Environment name; the names of the created resources start with it"
  type        = string
}

variable "kubeconfig_path" {
  description = "Kubeconfig for this deployment; null preserves the environment-based path"
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "ID of the VPC of the load balancer and its target groups"
  type        = string
}

variable "subnet_ids" {
  description = "IDs of the subnets, by subnet key"
  type        = map(string)
}

variable "tenant" {
  description = "Customer identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "certificate_arn" {
  description = "ARN of the ACM certificate for the HTTPS listener. Set: HTTPS on port 443 (TLS 1.3/1.2 policy) and HTTP redirects to it. Null: plain HTTP only"
  type        = string
  default     = null

  validation {
    condition     = var.certificate_arn == null || can(regex("^arn:[a-z-]+:acm:", var.certificate_arn))
    error_message = "certificate_arn must be an ACM certificate ARN (arn:aws:acm:...)."
  }
}

variable "entry_service" {
  description = "Service of the entry Gateway that the ALB forwards to, and the path of its health check"
  type = object({
    name              = optional(string, "entry")
    namespace         = optional(string, "ingress")
    health_check_path = optional(string, "/healthz")
  })
  default = {}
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

variable "internal" {
  description = "Create an internal (private) load balancer, reachable from inside the VPC and connected networks only. Default false: internet-facing"
  type        = bool
  default     = false
}

variable "ingress_cidrs" {
  description = "IPv4 CIDR blocks allowed to reach the load balancer on ports 80 and 443; one security group rule per block and port. The default allows every address; narrow it together with internal = true for a private ALB"
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = length(var.ingress_cidrs) > 0 && alltrue([for c in var.ingress_cidrs : can(cidrnetmask(c))])
    error_message = "ingress_cidrs must be a non-empty list of valid IPv4 CIDR blocks (for example 10.0.0.0/8)."
  }
}
