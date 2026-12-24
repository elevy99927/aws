# Nothing comes in at all: people use SSM Session Manager, and a delivery reaches the Lambda, not the host.
# Out: HTTPS and HTTP to anywhere (GitHub, SSM, S3, DynamoDB, apt, the guests' image build), and the platform's
# issuer and chat ports to the platform's address only. Inference (443) is covered by the HTTPS rule.
resource "aws_security_group" "host" {
  name        = "${local.name}-host"
  description = "Sandbox host: no inbound rule"
  vpc_id      = data.aws_vpc.platform.id
  tags        = { Name = "${local.name}-host" }
}

resource "aws_vpc_security_group_egress_rule" "out" {
  for_each          = { https = 443, http = 80 }
  security_group_id = aws_security_group.host.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
  description       = "${each.key} out"
  tags              = { Name = "${local.name}-${each.key}-out" }
}

resource "aws_vpc_security_group_egress_rule" "platform" {
  for_each          = { for k, v in local.platform_ports : k => v if k != "inference" }
  security_group_id = aws_security_group.host.id
  cidr_ipv4         = "${local.platform["private-ip"]}/32"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
  description       = "platform ${each.key}"
  tags              = { Name = "${local.name}-platform-${each.key}" }
}
