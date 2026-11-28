# The platform root's second provider (Bedrock's Region), pointed at Floci the same way. run.sh copies it into
# the platform's working copy only.
provider "aws" {
  alias                       = "bedrock"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  endpoints {
    bedrock = "http://127.0.0.1:4566"
    sts     = "http://127.0.0.1:4566"
  }
}
