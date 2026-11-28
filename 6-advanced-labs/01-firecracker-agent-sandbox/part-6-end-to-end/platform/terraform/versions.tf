# The platform: one EC2 host with LiteLLM (model access through Bedrock) and the chat server (Synapse).
# Other roots are its clients: they read what they need from Parameter Store (contract.tf), never this state.
terraform {
  required_version = "~> 1.17"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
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
      Root       = "platform"
      Deployment = var.deployment
    }
  }
}

data "aws_caller_identity" "me" {}
data "aws_partition" "this" {}
