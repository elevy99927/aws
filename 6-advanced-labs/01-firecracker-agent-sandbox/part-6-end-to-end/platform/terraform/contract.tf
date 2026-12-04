# The contract: what a client root needs, as plain String parameters under /<deployment>/. A client reads these
# with data sources and never this root's state. Bump contract_version when a field changes meaning; clients
# refuse a version they don't know.
#
# Written by the host, not here (and deleted by scripts/teardown.sh):
#   ca-cert                          the CA certificate (public)
#   ready                            instance id, boot time, bundle hash, CA fingerprint, the clients set up
#   clients/<name>/issuer-token      SecureString
#   clients/<name>/matrix-bot-token  SecureString
locals {
  contract_version = "1"
  hostname         = "platform.internal" # the name on the gateway's certificate, on every port
  contract = {
    "contract-version" = local.contract_version
    "vpc-id"           = aws_vpc.this.id
    "route-table-id"   = aws_route_table.public.id
    "client-sg-id"     = aws_security_group.client.id
    "private-ip"       = var.private_ip
    "hostname"         = local.hostname
    "ports"            = jsonencode(local.client_ports)
    "models"           = jsonencode(sort(keys(var.models)))
    "clients"          = jsonencode(var.clients)
  }
}

resource "aws_ssm_parameter" "contract" {
  for_each = local.contract
  name     = "/${var.deployment}/${each.key}"
  type     = "String"
  value    = each.value
  tier     = "Standard"
}
