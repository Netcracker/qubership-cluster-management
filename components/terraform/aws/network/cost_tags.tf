# FinOps cost-allocation tags (docs/deployment.md#cost-allocation-tags): every cloud resource of the stack carries them.
# AWS applies them through the provider's default_tags, GCP through default_labels, Azure through `tags` on each
# resource. The same file is in every cloud module; keep the copies identical.
# Keys and values follow the strictest provider (GCP labels), so one stack tags the same way on every cloud.

variable "cost_tags" {
  description = "Extra cost-allocation tags, for example `{ cost-center = \"cc-1234\", owner = \"team-x\" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name"
  type        = map(string)
  default     = {}

  validation {
    condition = alltrue([
      for k, v in var.cost_tags : can(regex("^[a-z][a-z0-9_-]{0,62}$", k)) && can(regex("^[a-z0-9_-]{0,63}$", v))
    ])
    error_message = "cost_tags: keys must match ^[a-z][a-z0-9_-]{0,62}$ and values ^[a-z0-9_-]{0,63}$ (GCP label rules, valid on every provider)."
  }

  validation {
    condition     = alltrue([for k in keys(var.cost_tags) : !startswith(k, "qcm-")])
    error_message = "cost_tags: keys that start with qcm- are reserved for run_tags."
  }
}

variable "run_tags" {
  description = "Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed"
  type        = map(string)
  default     = {}

  validation {
    condition = length(var.run_tags) == 0 || try(
      length(var.run_tags) == 4
      && can(regex("^[a-z0-9][a-z0-9_-]{0,62}$", var.run_tags["qcm-run-id"]))
      && can(regex("^[a-z0-9][a-z0-9_-]{0,62}$", var.run_tags["qcm-owner"]))
      && contains(["nightly", "dev"], var.run_tags["qcm-flow"])
      && can(regex("^[1-9][0-9]{9}$", var.run_tags["qcm-expires-at"])),
      false
    )
    error_message = "run_tags: set all of qcm-run-id and qcm-owner (lowercase letters, digits, _ and -, up to 63), qcm-flow (nightly or dev) and qcm-expires-at (10 digits, epoch seconds), and nothing else; or leave it empty."
  }
}

# The state keeps the run tags of the first apply. Other values in a later plan fail it: a moved expiry would hide a
# forgotten environment from the cleanup, and it would also roll the node groups through their launch template.
# A plan without run tags is not refused: a permanent stack must not get a resource only for this check.
resource "terraform_data" "run" {
  count = length(var.run_tags) == 0 ? 0 : 1
  input = var.run_tags

  lifecycle {
    ignore_changes = [input]

    postcondition {
      condition     = self.output == var.run_tags
      error_message = "run_tags differ from those this environment was created with. Pass the same values, or destroy the environment and start a new run."
    }
  }
}

locals {
  # Atmos passes tenant, stage, environment and cloud to every component (stack name_template). Values are made
  # label-safe (lowercase, other characters to '-', 63 at most); a var that is not set (null) is left out.
  cost_tags_mandatory = {
    tenant      = var.tenant
    stage       = var.stage
    environment = var.environment
    cloud       = var.cloud
    managed-by  = "qubership-cluster-management"
  }
  cost_tags = merge(var.cost_tags, var.run_tags, {
    for k, v in local.cost_tags_mandatory : k => substr(replace(lower(v), "/[^a-z0-9_-]/", "-"), 0, 63) if v != null
  })
}
