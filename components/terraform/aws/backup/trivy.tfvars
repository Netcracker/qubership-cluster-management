# Representative inputs for `task lint:trivy` (trivy config --tf-vars): without a plan for_each drops the plan.
# Same values as the variables block of tests/backup.tftest.hcl.
environment = "t-s"
plans = {
  daily = {
    rules = { daily = { schedule = "cron(0 3 * * ? *)", delete_after_days = 35 } }
  }
}
