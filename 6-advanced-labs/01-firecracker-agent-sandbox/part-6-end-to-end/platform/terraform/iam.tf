# The platform host's role. It's the only role in this lab that may call Bedrock.
locals {
  arn_prefix  = "arn:${data.aws_partition.this.partition}"
  account     = data.aws_caller_identity.me.account_id
  param_arn   = "${local.arn_prefix}:ssm:${var.region}:${local.account}:parameter/${var.deployment}"
  log_arn     = "${local.arn_prefix}:logs:${var.region}:${local.account}:log-group:/${var.deployment}/*"
  profile_ids = toset(values(var.models))
}

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "platform" {
  name               = "${local.name}-host"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

resource "aws_iam_instance_profile" "platform" {
  name = "${local.name}-host"
  role = aws_iam_role.platform.name
}

# What the SSM Agent needs for Session Manager and Run Command, and nothing more. The managed
# AmazonSSMManagedInstanceCore also allows ssm:GetParameter and ssm:GetParameters on every parameter in the
# account, which would let any host read every client's tokens, so neither host in this lab uses it.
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
  role   = aws_iam_role.platform.id
  policy = data.aws_iam_policy_document.ssm_agent.json
}

# Bedrock: invoke through the inference profiles only. The profile routes a request to one of its Regions, so
# the foundation model in each of those Regions is allowed too, but only when the call comes through a profile.
# The Regions are read from the profile, not typed here.
data "aws_bedrock_inference_profile" "model" {
  provider             = aws.bedrock
  for_each             = local.profile_ids
  inference_profile_id = each.value
}

provider "aws" {
  alias  = "bedrock"
  region = var.bedrock_region
}

locals {
  profile_arns = sort([for p in data.aws_bedrock_inference_profile.model : p.inference_profile_arn])
  model_arns   = sort(distinct(flatten([for p in data.aws_bedrock_inference_profile.model : [for m in p.models : m.model_arn]])))
}

data "aws_iam_policy_document" "platform" {
  statement {
    sid       = "InvokeThroughProfiles"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = local.profile_arns
  }
  statement {
    sid       = "FoundationModelsBehindProfiles"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = local.model_arns
    condition {
      test     = "StringEquals"
      variable = "bedrock:InferenceProfileArn"
      values   = local.profile_arns
    }
  }
  statement {
    sid       = "ReadOwnParameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = ["${local.param_arn}/*"]
  }
  # Written by the host itself, never by Terraform: the CA certificate, the readiness record, the clients' tokens.
  statement {
    sid     = "WriteHostParameters"
    actions = ["ssm:PutParameter", "ssm:DeleteParameter", "ssm:AddTagsToResource"]
    resources = [
      "${local.param_arn}/ca-cert",
      "${local.param_arn}/ready",
      "${local.param_arn}/clients/*",
    ]
  }
  statement {
    sid       = "ReadBundle"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.bundle.arn}/bootstrap/*"]
  }
  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${local.log_arn}:*"]
  }
}

resource "aws_iam_role_policy" "platform" {
  name   = "platform"
  role   = aws_iam_role.platform.id
  policy = data.aws_iam_policy_document.platform.json
}
