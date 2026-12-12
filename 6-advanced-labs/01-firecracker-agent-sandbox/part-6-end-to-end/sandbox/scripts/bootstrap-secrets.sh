#!/bin/bash
# Creates the sandbox's two secrets in Parameter Store, before the first apply. Terraform never sees their values:
# it only knows their names.
#   /<deployment>/webhook-secret   random, made here; read by the webhook Lambda and by scripts/webhook.sh
#   /<deployment>/github-token     your fine-grained token, typed without echo (or from GITHUB_TOKEN_FILE)
# An existing parameter is kept. --rotate-webhook replaces the webhook secret (then run scripts/webhook.sh again).
# No value is ever on a command line, printed, or logged: each request goes through a private temporary file.
#   DEPLOYMENT=agents-sandbox ./bootstrap-secrets.sh [--rotate-webhook]
set -euo pipefail
DEPLOYMENT=${DEPLOYMENT:-agents-sandbox}
ROTATE=${1:-}

exists() {
  [ "$(aws ssm describe-parameters --parameter-filters "Key=Name,Values=$1" --query 'length(Parameters)' --output text)" = 1 ]
}

# put NAME: the value comes on stdin.
put() {
  local f
  f=$(mktemp) # mode 0600
  trap 'rm -f "$f"' RETURN
  python3 -c 'import json, sys; json.dump({"Name": sys.argv[1], "Type": "SecureString", "Overwrite": True, "Tier": "Standard",
    "Value": sys.stdin.read().strip()}, sys.stdout)' "$1" > "$f"
  aws ssm put-parameter --cli-input-json "file://$f" > /dev/null
  echo "stored $1"
}

WEBHOOK=/$DEPLOYMENT/webhook-secret
if exists "$WEBHOOK" && [ "$ROTATE" != --rotate-webhook ]; then
  echo "kept $WEBHOOK"
elif [ -n "${WEBHOOK_SECRET_FILE:-}" ]; then # the tests use a known value
  put "$WEBHOOK" < "$WEBHOOK_SECRET_FILE"
else
  python3 -c 'import secrets; print(secrets.token_hex(32))' | put "$WEBHOOK"
fi

TOKEN=/$DEPLOYMENT/github-token
if exists "$TOKEN"; then
  echo "kept $TOKEN"
elif [ -n "${GITHUB_TOKEN_FILE:-}" ]; then
  put "$TOKEN" < "$GITHUB_TOKEN_FILE"
else
  echo "GitHub token for the sandbox (fine-grained, one repository: Commit statuses and Pull requests, write)."
  read -r -s -p "Token (not shown): " value; echo
  [ -n "$value" ] || { echo "no token typed"; exit 1; }
  printf '%s' "$value" | put "$TOKEN"
  unset value
fi
