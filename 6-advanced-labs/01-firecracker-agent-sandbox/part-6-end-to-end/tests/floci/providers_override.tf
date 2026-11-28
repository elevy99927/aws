# Copied into a working copy of each root by run.sh, never into the roots in the repo. It points every AWS service
# the roots use at Floci on this computer, with Floci's fake credentials. A service missing from this list would
# go to the real AWS endpoint and fail there with the fake key, so the list must stay complete; run.sh also
# checks Terraform's debug log for any request that didn't go to 127.0.0.1.
provider "aws" {
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  s3_use_path_style           = true
  endpoints {
    bedrock  = "http://127.0.0.1:4566"
    dynamodb = "http://127.0.0.1:4566"
    ec2      = "http://127.0.0.1:4566"
    iam      = "http://127.0.0.1:4566"
    lambda   = "http://127.0.0.1:4566"
    logs     = "http://127.0.0.1:4566"
    s3       = "http://127.0.0.1:4566"
    ssm      = "http://127.0.0.1:4566"
    sts      = "http://127.0.0.1:4566"
  }
}
