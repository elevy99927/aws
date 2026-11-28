#!/bin/bash
# Prints Canonical's current Ubuntu 24.04 (x86_64, gp3) AMI id in the Region, from the public parameter Canonical
# publishes. Put it in terraform.tfvars as ami_id; Terraform never looks it up itself, so a plan doesn't change
# when Canonical publishes a new image.
set -euo pipefail
REGION=${1:-${AWS_REGION:-us-east-1}}
aws ssm get-parameter --region "$REGION" \
  --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query Parameter.Value --output text
