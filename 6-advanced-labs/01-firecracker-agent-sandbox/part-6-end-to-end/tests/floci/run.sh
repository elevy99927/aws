#!/bin/bash
# Part 6 on this computer, with no AWS account: both Terraform roots on Floci (the AWS emulator), and the platform's
# LiteLLM answering with a small Qwen model (LiteLLM -> Floci's Bedrock runtime -> Ollama).
#
#   ./run.sh                     up, terraform, litellm, down
#   ./run.sh up                  start Floci and Ollama, pull the model
#   ./run.sh terraform           apply, test and destroy both roots (in a fresh working copy)
#   ./run.sh litellm             start PostgreSQL and LiteLLM, run litellm_test.py
#   ./run.sh down [--purge]      stop the test containers (--purge also deletes the model volume)
#   KEEP=1 ./run.sh              leave the containers running at the end
#   OLLAMA_MODEL=qwen2.5:1.5b    another Qwen model (default qwen2.5:0.5b, about 400 MB)
#
# Never the real AWS: fake credentials, no AWS config or credentials file, every endpoint on 127.0.0.1, and at the
# end a check that Terraform sent no request to any other host. Needs Docker, Terraform, the AWS CLI, Python 3.
# ok() always succeeds, so "A && ok || no" is an if-then-else here; the env file exists only at run time.
# shellcheck disable=SC2015,SC1091
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PART6=$(cd "$HERE/../.." && pwd)
ENDPOINT=http://127.0.0.1:4566
export OLLAMA_MODEL=${OLLAMA_MODEL:-qwen2.5:0.5b}
WORK=${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/part6-test.XXXXXX")}
mkdir -p "$WORK/logs"

# --- Floci only, never the real AWS ---
unset AWS_PROFILE AWS_DEFAULT_PROFILE AWS_SESSION_TOKEN AWS_SECURITY_TOKEN AWS_ROLE_ARN AWS_WEB_IDENTITY_TOKEN_FILE \
  AWS_CONTAINER_CREDENTIALS_FULL_URI AWS_CONTAINER_CREDENTIALS_RELATIVE_URI AWS_CA_BUNDLE
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 \
  AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null AWS_EC2_METADATA_DISABLED=true \
  AWS_ENDPOINT_URL=$ENDPOINT TF_IN_AUTOMATION=1 TF_INPUT=0

pass=0; fail=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
no() { echo "FAIL  $1"; fail=$((fail + 1)); }
step() { printf '\n== %s\n' "$*"; }
compose() { docker compose -f "$HERE/compose.yaml" --project-name p6-test "$@"; }

# The stack's secrets for this run only: random, in a private file, removed with the working copy.
stack_env() {
  [ -s "$WORK/stack/test.env" ] && return
  mkdir -p "$WORK/stack/config"
  (umask 077; python3 -c 'import secrets
print("PG_PASSWORD=" + secrets.token_hex(16))
print("LITELLM_MASTER_KEY=sk-" + secrets.token_hex(24))
print("LITELLM_SALT_KEY=sk-" + secrets.token_hex(24))' > "$WORK/stack/test.env")
  echo "LITELLM_CONFIG_DIR=$WORK/stack/config" >> "$WORK/stack/test.env"
}

up() {
  step "Floci and Ollama ($OLLAMA_MODEL)"
  local owner
  owner=$(docker ps --filter publish=4566 --format '{{.Names}}' | head -1)
  if [ -n "$owner" ] && [ "$owner" != p6-floci ]; then
    echo "Port 4566 is used by the container $owner. Stop it first (docker stop $owner)."; exit 1
  fi
  stack_env
  compose --env-file "$WORK/stack/test.env" up -d ollama floci
  for _ in $(seq 1 60); do curl -sf "$ENDPOINT/_floci/health" > /dev/null && break; sleep 2; done
  curl -sf "$ENDPOINT/_floci/health" > /dev/null || { echo "Floci didn't start"; exit 1; }
  docker exec p6-ollama ollama pull "$OLLAMA_MODEL" > /dev/null
  models=$(docker exec p6-ollama ollama list)
  grep -q "^$OLLAMA_MODEL" <<< "$models" || { echo "the model isn't there"; exit 1; }
  echo "Floci $(curl -s "$ENDPOINT/_floci/health" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'), Ollama with $OLLAMA_MODEL"
}

# A plan right after apply must show no change, apart from the known Floci differences (drift_check.py).
drift() {
  local root=$1
  terraform -chdir="$WORK/$root/terraform" plan -no-color -out="$WORK/$root.drift" > "$WORK/logs/$root-drift.txt" 2>&1
  if terraform -chdir="$WORK/$root/terraform" show -json "$WORK/$root.drift" | python3 -I "$HERE/drift_check.py" "$root"; then
    ok "$root: a plan after apply shows no real change"
  else
    no "$root: a plan after apply shows changes"
  fi
}

# expect_plan_error <what> <message part> <terraform args...>
expect_plan_error() {
  local what=$1 part=$2; shift 2
  if terraform -chdir="$WORK/sandbox/terraform" plan -no-color "$@" > "$WORK/logs/neg.txt" 2>&1; then
    no "$what: plan should have failed"
  elif grep -q -- "$part" "$WORK/logs/neg.txt"; then
    ok "$what: plan stops with \"$part\""
  else
    no "$what: plan failed, but not with \"$part\""; tail -5 "$WORK/logs/neg.txt"
  fi
}

terraform_tests() {
  step "A working copy in $WORK"
  rsync -a --exclude .terraform --exclude '*.tfstate*' --exclude .build --exclude '*.auto.tfvars' --exclude tests/ \
    "$PART6/" "$WORK/"
  cp "$HERE/providers_override.tf" "$WORK/platform/terraform/"
  cp "$HERE/bedrock_override.tf" "$WORK/platform/terraform/"
  cp "$HERE/providers_override.tf" "$WORK/sandbox/terraform/"
  # Floci's names: an Ubuntu 24.04 AMI alias, instance types it has, and a Bedrock profile it knows. The sizes
  # and the profile are the only differences from a real run.
  cat > "$WORK/platform/terraform/floci.auto.tfvars" << 'EOF'
ami_id            = "ami-ubuntu2404-amd64"
availability_zone = "us-east-1a"
instance_type     = "t3.medium"
models = {
  "review-model"  = "us.anthropic.claude-sonnet-4-5-20250929-v1:0"
  "summary-model" = "us.anthropic.claude-sonnet-4-5-20250929-v1:0"
}
EOF
  cat > "$WORK/sandbox/terraform/floci.auto.tfvars" << 'EOF'
ami_id            = "ami-ubuntu2404-amd64"
availability_zone = "us-east-1a"
instance_type     = "m5.large"
EOF
  export TF_LOG=DEBUG
  for root in platform sandbox; do
    export TF_LOG_PATH="$WORK/logs/terraform-$root.log"
    terraform -chdir="$WORK/$root/terraform" init -no-color > "$WORK/logs/$root-init.txt"
    terraform -chdir="$WORK/$root/terraform" validate -no-color > /dev/null && ok "$root: validate"
  done

  step "The platform"
  export TF_LOG_PATH="$WORK/logs/terraform-platform.log"
  terraform -chdir="$WORK/platform/terraform" apply -auto-approve -no-color > "$WORK/logs/platform-apply.txt" 2>&1 &&
    ok "platform: apply ($(grep -o '[0-9]* added' "$WORK/logs/platform-apply.txt"))" || { no "platform: apply"; tail -20 "$WORK/logs/platform-apply.txt"; return; }
  drift platform
  n=$(aws ssm get-parameters-by-path --path /llm-platform --query 'length(Parameters)' --output text)
  [ "$n" = 9 ] && ok "platform: the contract has its 9 parameters" || no "platform: the contract has $n parameters, not 9"
  ami=$("$WORK/platform/scripts/latest-ami.sh" 2>&1) && [[ $ami == ami-* ]] && ok "latest-ami.sh prints $ami" || no "latest-ami.sh: $ami"

  step "The sandbox: the contract's checks"
  export TF_LOG_PATH="$WORK/logs/terraform-sandbox.log"
  expect_plan_error "a model the platform doesn't offer" "must be aliases the platform offers" -var review_model=gpt-model
  expect_plan_error "a client the platform doesn't know" "has no client named nobody" -var client_name=nobody
  expect_plan_error "a platform that isn't there" "couldn't find resource" -var platform_deployment=no-such-platform
  expect_plan_error "more jobs than slots" "max_concurrent_jobs" -var max_concurrent_jobs=5
  expect_plan_error "a subnet outside the platform's VPC" "is not inside the platform's VPC" -var subnet_cidr=10.99.1.0/24

  step "The sandbox"
  (umask 077; printf 'CANARY-webhook-%s' "$(date +%s%N)" > "$WORK/canary-webhook"; printf 'CANARY-token-%s' "$(date +%s%N)" > "$WORK/canary-token")
  WEBHOOK_SECRET_FILE=$WORK/canary-webhook GITHUB_TOKEN_FILE=$WORK/canary-token "$WORK/sandbox/scripts/bootstrap-secrets.sh" > /dev/null &&
    "$WORK/sandbox/scripts/bootstrap-secrets.sh" | grep -c kept | grep -q 2 && ok "bootstrap-secrets.sh stores both, and keeps them on a second run" ||
    no "bootstrap-secrets.sh"
  terraform -chdir="$WORK/sandbox/terraform" apply -auto-approve -no-color > "$WORK/logs/sandbox-apply.txt" 2>&1 &&
    ok "sandbox: apply ($(grep -o '[0-9]* added' "$WORK/logs/sandbox-apply.txt"))" || { no "sandbox: apply"; tail -20 "$WORK/logs/sandbox-apply.txt"; return; }
  drift sandbox

  step "The webhook, on the deployed Function URL"
  url=$(terraform -chdir="$WORK/sandbox/terraform" output -raw webhook_url)
  table=$(terraform -chdir="$WORK/sandbox/terraform" output -raw ledger_table)
  if python3 -I "$HERE/webhook_test.py" "$url" "$WORK/canary-webhook" "$table" elevy99927/fc-agents-sample; then
    ok "webhook_test.py"
  else
    no "webhook_test.py"
  fi

  step "Bundles: the same bytes whatever the files' times and modes"
  find "$WORK/sandbox/host" "$WORK/platform/host" "$WORK/sandbox/lambda" -type f -exec touch -d '2031-01-01 00:00' {} +
  chmod 0600 "$WORK/sandbox/host/versions.lock" "$WORK/platform/host/versions.lock"
  for root in platform sandbox; do
    terraform -chdir="$WORK/$root/terraform" plan -no-color -out="$WORK/$root.touch" > /dev/null 2>&1
    terraform -chdir="$WORK/$root/terraform" show -json "$WORK/$root.touch" | python3 -c '
import json, sys
bad = [rc["address"] for rc in json.load(sys.stdin)["resource_changes"]
       if rc["type"] in ("aws_s3_object", "aws_lambda_function") and rc["change"]["actions"] != ["no-op"]]
sys.exit(1 if bad else 0)' && ok "$root: no bundle or function change after touch and chmod" || no "$root: a bundle changed"
  done
  chmod 0644 "$WORK/sandbox/host/versions.lock" "$WORK/platform/host/versions.lock"

  step "Secrets: the canaries are nowhere Terraform writes"
  found=0
  for c in "$WORK/canary-webhook" "$WORK/canary-token"; do
    v=$(cat "$c")
    grep -r -l -F -- "$v" "$WORK/platform/terraform" "$WORK/sandbox/terraform" "$WORK/logs" 2> /dev/null && found=1
    for root in platform sandbox; do
      terraform -chdir="$WORK/$root/terraform" show -json > "$WORK/$root.state.json"
      grep -q -F -- "$v" "$WORK/$root.state.json" && found=1
    done
  done
  [ $found = 0 ] && ok "no canary in the states, plans, archives, user data or logs" || no "a canary leaked"

  step "Teardown order"
  (cd "$WORK/platform/scripts" && ./teardown.sh --check > "$WORK/logs/teardown-1.txt" 2>&1) &&
    no "teardown check passed with the sandbox still there" || ok "teardown check refuses while the sandbox is in the VPC"
  terraform -chdir="$WORK/sandbox/terraform" destroy -auto-approve -no-color > "$WORK/logs/sandbox-destroy.txt" 2>&1 &&
    ok "sandbox: destroy" || no "sandbox: destroy"
  aws ssm delete-parameters --names /agents-sandbox/webhook-secret /agents-sandbox/github-token > /dev/null
  (cd "$WORK/platform/scripts" && ./teardown.sh --check > "$WORK/logs/teardown-2.txt" 2>&1) &&
    ok "teardown check passes once the sandbox is gone" || no "teardown check still refuses"
  export TF_LOG_PATH="$WORK/logs/terraform-platform.log"
  terraform -chdir="$WORK/platform/terraform" destroy -auto-approve -no-color > "$WORK/logs/platform-destroy.txt" 2>&1 &&
    ok "platform: destroy" || no "platform: destroy"
  unset TF_LOG TF_LOG_PATH

  step "Every request Terraform sent"
  hosts=$(cat "$WORK"/logs/terraform-*.log | { grep -oE 'http\.url=[^ ]+' || true; } | sed -E 's#http\.url="?https?://([^/:"]+).*#\1#' | sort | uniq -c)
  echo "$hosts"
  others=$(echo "$hosts" | awk '{print $2}' | grep -v -x -e 127.0.0.1 -e localhost || true)
  [ -z "$others" ] && [ -n "$hosts" ] && ok "every request went to 127.0.0.1" || no "requests to: ${others:-none logged}"
}

litellm_tests() {
  step "PostgreSQL and the platform's LiteLLM, with the platform's config pointed at Floci"
  stack_env
  python3 -I "$PART6/platform/host/stack/render_config.py" --region us-east-1 --bedrock-endpoint http://p6-floci:4566 \
    --models '{"review-model": "us.anthropic.claude-haiku-5-5", "summary-model": "us.anthropic.claude-haiku-5-5"}' \
    > "$WORK/stack/config/config.yaml"
  chmod 0755 "$WORK/stack/config"; chmod 0644 "$WORK/stack/config/config.yaml"
  compose --env-file "$WORK/stack/test.env" up -d postgres litellm > /dev/null 2>&1
  for _ in $(seq 1 150); do curl -sf http://127.0.0.1:14000/health/liveliness > /dev/null && break; sleep 2; done
  curl -sf http://127.0.0.1:14000/health/liveliness > /dev/null || { no "LiteLLM didn't start"; docker logs p6-litellm 2>&1 | tail -20; return; }
  if (set -a; . "$WORK/stack/test.env"; set +a; LITELLM_URL=http://127.0.0.1:14000 python3 -I "$HERE/litellm_test.py"); then
    ok "litellm_test.py"
  else
    no "litellm_test.py"
  fi
  floci_ip=$(docker inspect p6-floci --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  n=$(docker logs p6-ollama 2>&1 | grep '"/v1/chat/completions"' | grep -c -F " $floci_ip " || true)
  [ "$n" -gt 0 ] && ok "Ollama got $n chat requests, all from Floci ($floci_ip)" || no "Ollama got no request from Floci"
}

down() {
  step "Stop the test containers"
  stack_env
  if [ "${1:-}" = --purge ]; then compose --env-file "$WORK/stack/test.env" down -v; else compose --env-file "$WORK/stack/test.env" down; fi
}

case ${1:-all} in
  up) up ;;
  terraform) terraform_tests ;;
  litellm) litellm_tests ;;
  down) down "${2:-}" ;;
  all)
    up
    terraform_tests
    litellm_tests
    [ "${KEEP:-}" = 1 ] || down
    ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
if [ "${1:-all}" != down ] && [ "${1:-all}" != up ]; then
  printf '\nrun.sh: %d passed, %d failed. Logs: %s/logs\n' "$pass" "$fail" "$WORK"
  [ "$fail" = 0 ]
fi
