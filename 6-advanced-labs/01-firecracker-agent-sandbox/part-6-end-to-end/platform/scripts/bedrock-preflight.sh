#!/bin/bash
# Run once per account, with your own identity, before the first platform apply.
# The first call to an Anthropic model on Bedrock subscribes the account to it through AWS Marketplace.
# The platform host's role may call the model but not subscribe, so this script makes that first call for you:
# one tiny request on each inference profile the platform uses (one output token, a fraction of a cent).
set -euo pipefail
REGION=${1:-${AWS_REGION:-eu-west-1}}
case "$REGION" in # the inference profile that matches the Region's geography
  eu-*) GEO=eu ;; us-*) GEO=us ;; ap-*) GEO=apac ;; *) GEO=global ;;
esac
PROFILES=${PROFILES:-$GEO.anthropic.claude-haiku-5-5}

aws sts get-caller-identity --query Arn --output text > /dev/null # fails early if you're not signed in

for p in $PROFILES; do
  echo "== $p"
  aws bedrock get-foundation-model-availability --region "$REGION" \
    --model-id "$(echo "$p" | sed -E 's/^(us|eu|apac|global)\.//')" \
    --query '{agreement: agreementAvailability.status, authorization: authorizationStatus}' --output text
  aws bedrock-runtime converse --region "$REGION" --model-id "$p" \
    --messages '[{"role": "user", "content": [{"text": "Reply with the word ok."}]}]' \
    --inference-config '{"maxTokens": 1}' \
    --query '{stop: stopReason, input: usage.inputTokens, output: usage.outputTokens}' --output text
done
echo "Bedrock is ready for the platform. Now: cd ../terraform && terraform apply"
