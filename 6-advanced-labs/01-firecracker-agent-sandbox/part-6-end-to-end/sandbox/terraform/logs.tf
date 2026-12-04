# One log group per service on the host (the Lambda's is in lambda.tf). The CloudWatch agent ships the JSON
# lines, each with run_id, sha and phase.
resource "aws_cloudwatch_log_group" "host" {
  for_each          = toset(["bootstrap", "supervisor", "launcher", "publisher", "matrix"])
  name              = "/${var.deployment}/${each.key}"
  retention_in_days = var.log_retention_days
}
