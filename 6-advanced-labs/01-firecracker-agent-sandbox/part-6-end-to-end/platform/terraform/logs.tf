# One log group per source on the host; the CloudWatch agent ships the JSON lines. No prompts or responses are
# logged anywhere (LiteLLM's store_prompts_in_spend_logs stays false).
resource "aws_cloudwatch_log_group" "host" {
  for_each          = toset(["bootstrap", "gateway", "litellm", "issuer", "synapse", "reconcile"])
  name              = "/${var.deployment}/${each.key}"
  retention_in_days = var.log_retention_days
}
