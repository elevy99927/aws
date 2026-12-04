# No secret here. Clients use the contract parameters, not these outputs.
output "instance_id" {
  value = aws_instance.platform.id
}

output "private_ip" {
  value = aws_instance.platform.private_ip
}

output "region" {
  value = var.region
}

output "subnet_id" {
  value = aws_subnet.platform.id
}

output "vpc_id" {
  value = aws_vpc.this.id
}

output "client_security_group_id" {
  value = aws_security_group.client.id
}

output "parameter_prefix" {
  value = "/${var.deployment}/"
}

output "bedrock_profiles" {
  value = local.profile_arns
}

output "session" {
  value = "aws ssm start-session --region ${var.region} --target ${aws_instance.platform.id}"
}

output "chat" {
  value = "../scripts/connect-chat.sh ${aws_instance.platform.id}   then open http://localhost:8080"
}
