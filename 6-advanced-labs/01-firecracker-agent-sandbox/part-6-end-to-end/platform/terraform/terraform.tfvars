ami_id         = "ami-079351fe31fba7f26" # Ubuntu 24.04, eu-west-1, from ../scripts/latest-ami.sh eu-west-1 (2026-12-12)
region         = "eu-west-1"
bedrock_region = "eu-west-1"
models = {
  "review-model"  = "eu.anthropic.claude-haiku-5-5"
  "summary-model" = "eu.anthropic.claude-haiku-5-5"
}
