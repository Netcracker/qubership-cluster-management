# Representative inputs for `task lint:trivy` (trivy config --tf-vars): without a policy for_each drops it.
# Same values as the variables block of tests/backup.tftest.hcl.
environment         = "t-s"
region              = "northeurope"
resource_group_name = "rg"
policies = {
  daily = { retention_daily_count = 30 }
}
