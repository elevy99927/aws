# The webhook: a Lambda with a public Function URL. Auth NONE because GitHub can't sign AWS requests; the
# signature check in app.py is the gate. With NONE, the provider (6.28 or newer) adds the two public permissions
# itself, so there's no aws_lambda_permission here to collide with them.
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
  authorization_type = "NONE"
  invoke_mode        = "BUFFERED"
}
