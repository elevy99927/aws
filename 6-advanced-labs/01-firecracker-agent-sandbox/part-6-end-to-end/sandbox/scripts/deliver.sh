#!/bin/bash
# deliver.sh <pr number> [opened|synchronize]: a webhook delivery, simulated. Nothing in this lab is reachable from the
# internet, so GitHub can't call the Function URL; this script does what GitHub would do:
#   1. reads the pull request from GitHub's public API (its two SHAs and the repository),
#   2. builds the pull_request event with a new delivery id,
#   3. signs the body with the webhook secret (X-Hub-Signature-256), as GitHub does,
#   4. sends it to the Function URL as a request signed with your own AWS identity (the URL's auth is AWS_IAM).
# The secret is read from Parameter Store into a variable and never printed.
#   cd sandbox/terraform && ../scripts/deliver.sh 1
set -euo pipefail
PR=${1:?usage: deliver.sh <pr number> [opened|synchronize]}
ACTION=${2:-opened}
[[ $PR =~ ^[0-9]{1,7}$ && $ACTION =~ ^(opened|synchronize)$ ]] || { echo "bad arguments"; exit 2; }
URL=$(terraform output -raw webhook_url)
REGION=$(terraform output -raw region)
SECRET_PARAM=$(terraform output -json parameters | python3 -c 'import json,sys; print(json.load(sys.stdin)["webhook_secret"])')
REPO=$(python3 -c 'import re; print(re.search(r"repos\s*=\s*\[\"([^\"]+)\"", open("terraform.tfvars").read()).group(1))')

BODY=$(mktemp); trap 'rm -f "$BODY"' EXIT
curl -fsS -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/$REPO/pulls/$PR" | python3 -c '
import json, sys
pr = json.load(sys.stdin)
event = {"action": sys.argv[1], "number": pr["number"],
         "pull_request": {"number": pr["number"], "title": pr["title"], "state": pr["state"],
                          "base": {"sha": pr["base"]["sha"], "ref": pr["base"]["ref"]},
                          "head": {"sha": pr["head"]["sha"], "ref": pr["head"]["ref"]}},
         "repository": {"full_name": pr["base"]["repo"]["full_name"], "private": pr["base"]["repo"]["private"]}}
json.dump(event, sys.stdout, separators=(",", ":"))' "$ACTION" > "$BODY"

SECRET=$(aws ssm get-parameter --region "$REGION" --name "$SECRET_PARAM" --with-decryption --query Parameter.Value --output text)
SIG=sha256=$(openssl dgst -sha256 -hmac "$SECRET" -r < "$BODY" | cut -d' ' -f1)
unset SECRET
DELIVERY=$(python3 -c 'import uuid; print(uuid.uuid4())')
eval "$(aws configure export-credentials --format env)"   # your identity, for the SigV4 signature only

echo "delivery $DELIVERY: pull_request.$ACTION for $REPO#$PR, head $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pull_request"]["head"]["sha"][:7])' "$BODY")"
curl -sS --aws-sigv4 "aws:amz:$REGION:lambda" --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" \
  ${AWS_SESSION_TOKEN:+-H "x-amz-security-token: $AWS_SESSION_TOKEN"} \
  -H 'Content-Type: application/json' -H 'X-GitHub-Event: pull_request' -H "X-GitHub-Delivery: $DELIVERY" \
  -H "X-Hub-Signature-256: $SIG" --data-binary "@$BODY" -w '\nHTTP %{http_code}\n' "$URL"
