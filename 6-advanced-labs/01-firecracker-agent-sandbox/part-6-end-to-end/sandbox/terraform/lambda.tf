# The webhook: a Lambda with a Function URL that only a signed AWS request can call (AWS_IAM). Nothing in this lab is
# reachable from the internet, so GitHub doesn't call it: a delivery is simulated with scripts/deliver.sh, a curl
# call signed with your own AWS identity, and the GitHub signature check in app.py still runs on every delivery.
# (To take real webhooks from GitHub you'd switch to NONE in an account where a public URL is allowed.)
data "archive_file" "ingress" {
  type             = "zip"
  source_file      = "${path.module}/../lambda/ingress/app.py"
  output_path      = "${path.module}/.build/ingress.zip"
  output_file_mode = "0644"
}

resource "aws_cloudwatch_log_group" "ingress" {
  name              = "/aws/lambda/${local.name}-ingress"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "ingress" {
  function_name    = "${local.name}-ingress"
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.14"
  handler          = "app.handler"
  filename         = data.archive_file.ingress.output_path
  source_code_hash = data.archive_file.ingress.output_base64sha256
  timeout          = 15
  memory_size      = 256

  environment {
    variables = {
      TABLE         = aws_dynamodb_table.ledger.name
      INSTANCE_ID   = aws_instance.host.id
      WAKE_DOCUMENT = aws_ssm_document.wake.name
      REPOS         = join(",", var.repos)
      SECRET_PARAM  = local.webhook_secret_param
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.ingress.name
  }

  depends_on = [aws_iam_role_policy.lambda]
}

resource "aws_lambda_function_url" "ingress" {
  function_name      = aws_lambda_function.ingress.function_name
  authorization_type = "AWS_IAM"
  invoke_mode        = "BUFFERED"
}
