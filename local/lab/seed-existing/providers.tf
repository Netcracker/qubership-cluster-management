# Floci of the lab environment, the same way as in components/terraform/aws/*/providers.tf. The fixture exists only for
# the lab, so there is no real-cloud branch.
provider "aws" {
  region     = var.region
  access_key = "test"
  secret_key = "test"

  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    ec2 = var.local_endpoint
    eks = var.local_endpoint
    iam = var.local_endpoint
    kms = var.local_endpoint
  }
}
