# The Firecracker host's role. One statement per job, each on named resources. It can't call Bedrock: model access
# goes through the platform with a 15-minute key.
data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "host" {
  name               = "${local.name}-host"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

resource "aws_iam_instance_profile" "host" {
  name = "${local.name}-host"
  role = aws_iam_role.host.name
}

# The same SSM Agent policy as the platform's: Session Manager and Run Command, without the managed policy's
# ssm:GetParameter on every parameter, so this host can't read another client's tokens.
data "aws_iam_policy_document" "ssm_agent" {
  statement {
    sid = "AgentCore"
    actions = [
      "ssm:UpdateInstanceInformation",
      "ssm:ListInstanceAssociations",
      "ssm:DescribeAssociation",
      "ssm:UpdateInstanceAssociationStatus",
      "ssm:GetDocument",
      "ssm:DescribeDocument",
    ]
    resources = ["*"]
  }
  statement {
    sid = "RunCommand"
    actions = [
      "ec2messages:AcknowledgeMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:FailMessage",
      "ec2messages:GetEndpoint",
      "ec2messages:GetMessages",
      "ec2messages:SendReply",
    ]
    resources = ["*"]
  }
  statement {
    sid = "SessionManager"
    actions = [
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ssm_agent" {
  name   = "ssm-agent"
  role   = aws_iam_role.host.id
  policy = data.aws_iam_policy_document.ssm_agent.json
}

data "aws_iam_policy_document" "host" {
  statement {
    sid = "Ledger"
    actions = [
      "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem",
      "dynamodb:ConditionCheckItem", "dynamodb:Query", "dynamodb:Scan",
    ]
    resources = [aws_dynamodb_table.ledger.arn, "${aws_dynamodb_table.ledger.arn}/index/*"]
  }
  statement {
    sid       = "Bundle"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/bootstrap/*"]
  }
  statement {
    sid       = "Runs"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/runs/*"]
  }
  statement {
    sid       = "ListRuns"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.artifacts.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["runs/*"]
    }
  }
  # Exact parameters only: its GitHub token, and from the platform the CA certificate, the readiness record and
  # its own client's tokens.
  statement {
    sid     = "Parameters"
    actions = ["ssm:GetParameter"]
    resources = [
      "${local.own_param_arn}/github-token",
      "${local.platform_param_arn}/ca-cert",
      "${local.platform_param_arn}/ready",
      "${local.platform_param_arn}/clients/${var.client_name}/issuer-token",
      "${local.platform_param_arn}/clients/${var.client_name}/matrix-bot-token",
    ]
  }
  # Written down even though nothing above allows them: the webhook secret is the Lambda's, and model access is
  # the platform's. A broader policy attached later still can't change that.
  statement {
    sid       = "NeverTheWebhookSecret"
    effect    = "Deny"
    actions   = ["ssm:GetParameter*"]
    resources = ["${local.own_param_arn}/webhook-secret"]
  }
  statement {
    sid       = "NeverBedrock"
    effect    = "Deny"
    actions   = ["bedrock:*"]
    resources = ["*"]
  }
  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${local.arn_prefix}:logs:${var.region}:${local.account}:log-group:/${var.deployment}/*:*"]
  }
}

resource "aws_iam_role_policy" "host" {
  name   = "sandbox-host"
  role   = aws_iam_role.host.id
  policy = data.aws_iam_policy_document.host.json
}
