# The sandbox: the Firecracker host, the webhook Lambda, the run ledger, the artifacts bucket and two SSM
# documents. It's a client of the platform root: it reads the platform's contract from Parameter Store
# (platform.tf), so apply the platform first and destroy it last.
terraform {
  required_version = "~> 1.17"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74" # 6.33 or newer for cpu_options.nested_virtualization
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.8"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project    = "agents-sandbox"
      Root       = "sandbox"
      Deployment = var.deployment
    }
  }
}

data "aws_caller_identity" "me" {}
data "aws_partition" "this" {}
