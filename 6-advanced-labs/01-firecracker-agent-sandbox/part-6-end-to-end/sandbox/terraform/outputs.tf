# No secret here.
output "webhook_url" {
  value = aws_lambda_function_url.ingress.function_url
}

output "instance_id" {
  value = aws_instance.host.id
}

output "region" {
  value = var.region
}

output "wake_document" {
  value = aws_ssm_document.wake.name
}

output "rerun_document" {
  value = aws_ssm_document.rerun.name
}

output "artifact_bucket" {
  value = aws_s3_bucket.artifacts.bucket
}

output "ledger_table" {
  value = aws_dynamodb_table.ledger.name
}

output "log_groups" {
  value = concat([aws_cloudwatch_log_group.ingress.name], sort([for g in aws_cloudwatch_log_group.host : g.name]))
}

output "parameters" {
  value = {
    webhook_secret = local.webhook_secret_param
    github_token   = local.github_token_param
  }
}

output "session" {
  value = "aws ssm start-session --region ${var.region} --target ${aws_instance.host.id}"
}
