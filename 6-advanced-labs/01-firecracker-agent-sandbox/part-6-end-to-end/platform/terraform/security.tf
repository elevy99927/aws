# Nothing comes in from the internet. Three ports come in from hosts that carry the "client" label:
#   443   inference (LiteLLM behind the gateway's path allowlist)
#   8443  the key issuer
#   8448  the chat API for bots
locals {
  client_ports = { inference = 443, issuer = 8443, chat = 8448 }
}

resource "aws_security_group" "platform" {
  name        = "${local.name}-host"
  description = "Platform host: client ports from the client group only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${local.name}-host" }
}

# The label a client host wears. It has no rules of its own (Terraform removes the default allow-all egress),
# so attaching it gives a client host nothing; it only lets the platform's rules recognize the client.
resource "aws_security_group" "client" {
  name        = "${local.name}-client"
  description = "Label for hosts allowed to use the platform. No rules of its own."
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${local.name}-client" }
}

resource "aws_vpc_security_group_ingress_rule" "from_clients" {
  for_each                     = local.client_ports
  security_group_id            = aws_security_group.platform.id
  referenced_security_group_id = aws_security_group.client.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  description                  = "${each.key} from client hosts"
  tags                         = { Name = "${local.name}-${each.key}" }
}

# Out: HTTPS (Bedrock, SSM, S3, the container registries, Docker's apt repository) and HTTP (Ubuntu's apt mirrors).
resource "aws_vpc_security_group_egress_rule" "out" {
  for_each          = { https = 443, http = 80 }
  security_group_id = aws_security_group.platform.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
  description       = "${each.key} out"
  tags              = { Name = "${local.name}-${each.key}-out" }
}
