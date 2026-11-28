#!/bin/bash
# Destroy the platform, but only when no client is left in its VPC. Without this check, terraform destroy would
# remove the host and its rules first and fail only at the VPC, with a client still running and now broken.
#   ./teardown.sh            check, then terraform destroy (asks for "yes"), then delete the host's parameters
#   ./teardown.sh --check    the check only
set -euo pipefail
cd "$(dirname "$0")/../terraform"

DEPLOYMENT=$(terraform output -raw parameter_prefix | tr -d /)
export AWS_REGION; AWS_REGION=$(terraform output -raw region)
VPC=$(terraform output -raw vpc_id)
CLIENT_SG=$(terraform output -raw client_security_group_id)
OWN_SUBNET=$(terraform output -raw subnet_id)

# Subnets in the VPC that this root didn't make, and network interfaces that wear the client label.
others=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" --query 'Subnets[].SubnetId' --output text |
  tr '\t' '\n' | grep -vxF "$OWN_SUBNET" || true)
enis=$(aws ec2 describe-network-interfaces --filters "Name=group-id,Values=$CLIENT_SG" \
  --query 'NetworkInterfaces[].NetworkInterfaceId' --output text)

if [ -n "$others$enis" ]; then
  echo "Clients are still using the platform. Destroy them first:"
  [ -n "$others" ] && echo "  subnets in $VPC: $others"
  [ -n "$enis" ] && echo "  network interfaces with the client label: $enis"
  exit 1
fi
echo "No client in $VPC."
[ "${1:-}" = "--check" ] && exit 0

terraform destroy
# What the host wrote itself (Terraform doesn't know these): the CA certificate, ready, the clients' tokens.
for p in $(aws ssm get-parameters-by-path --path "/$DEPLOYMENT" --recursive --query 'Parameters[].Name' --output text); do
  aws ssm delete-parameter --name "$p"
  echo "deleted $p"
done
