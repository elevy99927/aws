# The webhook Lambda: read the webhook secret, write three kinds of ledger item, wake this one host with this
# one document, write its own logs. It can't send the rerun document.
locals {
  arn_prefix           = "arn:${data.aws_partition.this.partition}"
  account              = data.aws_caller_identity.me.account_id
  own_param_arn        = "${local.arn_prefix}:ssm:${var.region}:${local.account}:parameter/${var.deployment}"
  platform_param_arn   = "${local.arn_prefix}:ssm:${var.region}:${local.account}:parameter/${var.platform_deployment}"
  webhook_secret_param = "/${var.deployment}/webhook-secret"
  github_token_param   = "/${var.deployment}/github-token"
}

resource "aws_iam_role" "lambda" {
  name = "${local.name}-ingress"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

data "aws_iam_policy_document" "lambda" {
  statement {
    sid       = "WebhookSecret"
    actions   = ["ssm:GetParameter"]
    resources = ["${local.own_param_arn}/webhook-secret"]
  }
  # A transaction needs the permission of each operation in it. Only the three item kinds the Lambda writes.
  statement {
    sid       = "Ledger"
    actions   = ["dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:GetItem"]
    resources = [aws_dynamodb_table.ledger.arn]
    condition {
      test     = "ForAllValues:StringLike"
      variable = "dynamodb:LeadingKeys"
      values   = ["DELIVERY#*", "RUN#*", "SHA#*"]
    }
  }
  statement {
    sid       = "WakeTheHost"
    actions   = ["ssm:SendCommand"]
    resources = [aws_instance.host.arn, aws_ssm_document.wake.arn]
  }
  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.ingress.arn}:*"]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "ingress"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda.json
}
