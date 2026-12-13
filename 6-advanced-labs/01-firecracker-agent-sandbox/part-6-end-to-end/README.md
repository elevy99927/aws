# Agents Sandbox, Part 6: the full system and the model platform

[⬅ Part 5](../part-5-parallel-microvms/README.md)

*Firecracker Lab: Run AI Agents in Isolated MicroVMs*, Part 6 of 8. Parts 2 to 5 built the sandbox by hand. From here on, the AI agents join it, and the lab starts from the full solution in Terraform. This part shows the big picture, then builds the first half: **the model platform**, the only place that can talk to the model.

<!-- video: add the embed when Part 6 is uploaded -->

**Before you start:** [Part 5](../part-5-parallel-microvms/README.md), with two jobs running side by side.

## The big picture

![Part 6: the full solution, a pull request in, a review comment out](images/part-6-end-to-end.jpg)
<sub>Diagram source: [images/part-6-end-to-end.drawio](images/part-6-end-to-end.drawio)</sub>

- **From a pull request to a scan:** as in Part 5, a pull request fires the webhook, and the Lambda wakes the scan through Systems Manager.
- **The run ledger:** a DynamoDB table. Every request that reaches the Lambda is written there, and every run updates its own record: what came in, what ran, and how it ended. Part 8 reads it.
- **Two EC2 hosts:**
  - the **Firecracker host**, with the microVMs: the three scanners and two AI reviewers in a review microVM, and a second, smaller microVM that writes the summary for the pull request;
  - the **platform**, the only host that can talk to the model. It runs LiteLLM (the proxy to the model), a gateway in front of it, and a Matrix server for the chat rooms.
- **At the end,** the pull request gets one comment with the review, and each run gets its own chat room.

**Nothing in this lab is reachable from the internet.** No security group has an inbound rule from the internet, and people connect with Session Manager. The webhook's Function URL will use IAM auth, not public access, and in Parts 7 and 8 a delivery is simulated with a signed `curl` call. (The sandbox's Terraform still has `authorization_type = "NONE"`; it changes before that root is applied in Part 7. This part applies only the platform.)

## Two Terraform folders

| Folder | What it creates |
|---|---|
| [`platform/`](platform/) | The network, the platform host (LiteLLM, the gateway, the key issuer, the chat server), and the model access. Other labs can use it too. |
| [`sandbox/`](sandbox/) | The Firecracker host, the webhook Lambda, the run ledger (DynamoDB), the artifacts bucket and two SSM documents. A client of the platform. |

Why two? The platform should be reusable in later labs, so it stands on its own. The sandbox never reads the platform's Terraform state: the platform publishes what a client needs in Parameter Store (the "contract": the VPC, the route table, the client security group, the private address, the ports, the models), and the sandbox reads it from there.

Apply the platform first, destroy it last (`platform/scripts/teardown.sh` refuses while a client is still in the platform's VPC). **This part applies only the platform.**

## What changed from Part 5, and why

| Part 5 | Part 6 | Why |
|---|---|---|
| Built by hand, script by script | The full solution in Terraform, two roots | The system is now too big to rebuild by hand for every test |
| One microVM per job: clone, scan, report | A review microVM, then a separate summary microVM that sees only normalized records, never the code | Text planted in the pull request can't steer what gets posted |
| The guest reached the internet through NAT | The guest reaches github.com only in the fetch stage, through a proxy, and the platform's gateway after that | The AI reviewers run code from a pull request: no internet, no AWS credentials |
| No model | Claude Haiku 5.5 on Bedrock, through the platform | A guest holds one short-lived key, and nothing else |
| The webhook Lambda had a public Function URL | IAM auth on the Function URL (from Part 7); deliveries simulated with `curl` | No inbound traffic from the internet |

## Part A: The Firecracker host

Built in Part 7. In short:
- **No SSH, no port 22.** The Lambda starts a scan through Systems Manager, and that's also how you connect.
- **The supervisor** takes the job, and drives the run through its stages: fetch, review, summary.
- **Two slots,** so two runs can work side by side. Each slot has its own TAP device and its own user.
- **The jailer,** Firecracker's own launcher, starts every microVM as the slot's user, with its own CPU and memory limits.
- **The guest's address comes from a kernel boot argument** (`ip=...`), so the host never mounts the guest's disk.
- **What a guest can reach:** a firewall denies everything by default, and opens only what the current stage needs. In the fetch stage, a proxy lets the guest reach github.com, and nothing else, to fetch the pull request by its two commit IDs, from the allowlisted repository only. For the model, a small gateway on the host passes the guest's connection on to the platform. The host itself has no Docker: Docker runs inside the review microVM, for PR-Agent and OpenCode.

## Part B: The model platform

### Why a platform

A guest runs code from a pull request, so it never gets AWS credentials. The model is Claude, on Amazon Bedrock. Between the guest and Bedrock sits **LiteLLM**, a proxy: a tool sends it a normal chat request with a key, and LiteLLM calls Bedrock with the platform host's role. So only the platform host can spend money on Bedrock; the Firecracker host can't, and a guest holds one short-lived key.

### The model

Claude Haiku 5.5, the cheapest current Claude model. The tools never ask for a model by name; they ask for an **alias**: `review-model` and `summary-model`. Both point to Haiku today, so switching models is a one-line change in the platform's input (`models` in `terraform.tfvars`), with no change to the solution.

### What runs on the platform host

| What | How it runs |
|---|---|
| LiteLLM and its PostgreSQL database | Docker containers, pinned by image digest. Bootstrap checks LiteLLM's signature with `cosign` |
| The gateway (nginx), the key issuer, reconcile | On the host, under systemd, each as its own user |
| The Matrix server (Synapse), for the chat rooms | Part 8 (`chat_enabled = false` until then) |

Why pin by digest and check the signature: on 2026-10-21, LiteLLM's release pipeline was compromised and a malicious version (1.107.0) was pushed to PyPI and to the Docker registry ([BleepingComputer](https://bleepingcomputer.com/news/security/litellm-release-pipeline-hacked-to-distribute-info-stealer-malware), [Mend](https://mend.io/blog/litellm-1-107-0-compromised)). So the platform never trusts a moving tag.

A firewall rule lets only root and LiteLLM's own user reach the instance metadata, so nothing else on the host can borrow the role.

### One model request

guest → `platform.internal` (in the guest, `172.16.255.1`, on its own host) → the host's local gateway, which passes the TLS connection on as is → the platform's gateway on port 443, which ends TLS and checks the path → LiteLLM, which checks the key, its model, its budget and its expiry → Bedrock.

### The gateway and its CA

The gateway lets through one thing, a chat completion request ([`platform/host/gateway/platform.conf.in`](platform/host/gateway/platform.conf.in)):

```nginx
server {
    listen @PRIVATE_IP@:443 ssl;
    server_name platform.internal;
    client_max_body_size 2m;
    location = /v1/chat/completions { limit_except POST { deny all; } include /etc/nginx/platform-litellm.inc; }
    location = /chat/completions    { limit_except POST { deny all; } include /etc/nginx/platform-litellm.inc; }
    location / { return 404; }
}
```

LiteLLM's other routes (keys, spend, the admin UI) all answer 404 through the gateway, even with a valid key. The certificate comes from the platform's own CA, created on first boot; only the CA's public certificate is published (`/llm-platform/ca-cert`). Each client trusts that CA and checks the name `platform.internal`. The CA sets its key usage fields, because Python 3.14 (the AI reviewer) refuses a CA without them.

### The issuer: keys for 15 minutes

LiteLLM's master key never leaves the platform host. The **issuer** makes the keys: a client host asks it for a key for one run and one phase, on port 8443, with its own token. The key lives 15 minutes, works for one model alias, and has a budget cap. The client can't choose any of that: the lifetime, the budget and the models come from the platform's settings ([`platform/terraform/variables.tf`](platform/terraform/variables.tf)):

```hcl
  default = {
    "agents-sandbox" = {
      models           = ["review-model", "summary-model"]
      key_budget_usd   = 0.5
      daily_budget_usd = 5
    }
  }
```

Each client also gets at most four keys alive at once and twenty an hour, so even a stolen client token can't mint budget without end.

## Part C: Deploy the platform

**Region.** The defaults are `us-east-1` and the US inference profile. This run used **`eu-west-1`** with the EU profile, set in `platform/terraform/terraform.tfvars`:

```hcl
ami_id         = "ami-079351fe31fba7f26" # ../scripts/latest-ami.sh eu-west-1
region         = "eu-west-1"
bedrock_region = "eu-west-1"
models = {
  "review-model"  = "eu.anthropic.claude-haiku-5-5"
  "summary-model" = "eu.anthropic.claude-haiku-5-5"
}
```

### 1. The Bedrock preflight

The first call to an Anthropic model on Bedrock subscribes the account to it through AWS Marketplace, and the platform's role isn't allowed to do that. So [`platform/scripts/bedrock-preflight.sh`](platform/scripts/bedrock-preflight.sh) makes that one call with your own identity: one output token, a fraction of a cent.

```bash
cd platform/scripts
./bedrock-preflight.sh eu-west-1
```

![The Bedrock preflight: one call on the EU inference profile](images/part-6-01-bedrock-preflight.jpg)

### 2. Apply

```bash
cd ../terraform
./../scripts/latest-ami.sh eu-west-1     # put it in terraform.tfvars as ami_id
terraform init
terraform apply
```

In this run: **41 resources**, about a minute. From now on, the platform host costs money while it runs.

![terraform apply in platform/terraform: 41 resources](images/part-6-02-terraform-apply.jpg)

*The IDs in the terminal images are masked.*

### 3. The health gate

Terraform is done, but the host isn't. Its bootstrap installs the packages, creates the secrets and the CA, starts the gateway, pulls the images and checks LiteLLM's signature, starts the stack and the issuer, creates the client's token, and then runs a health gate: a test key, and a real call on each model alias. Only when every check passes, the host writes the `ready` parameter. In this run, the host was **ready about 4.5 minutes after `apply`** (stage 0, the bundle download and the AWS CLI, took the first two).

![The bootstrap log on the platform host](images/part-6-03-bootstrap-log.jpg)

In the Console: **Systems Manager → Parameter Store → `/llm-platform/ready`**. The value records when the host booted, the hashes of the bundle and of the CA certificate, the clients it serves, and when the health gate passed (`written`). The last modified user is the platform host's own role: only the host writes it.

![The ready parameter in Parameter Store](images/part-6-05-ready-parameter.jpg)

### 4. A key from the platform

Now the same steps the sandbox host will take, from a Session Manager session on the platform host: read the client token and the CA from Parameter Store, ask the issuer for a key, send one chat request through the gateway, try the same key on another model, delete it, and try it again.

```bash
P=/llm-platform
IP=$(aws ssm get-parameter --name $P/private-ip --query Parameter.Value --output text)
aws ssm get-parameter --name $P/ca-cert --query Parameter.Value --output json \
  | python3 -c 'import json,sys; print(json.load(sys.stdin))' > platform-ca.crt
TOKEN=$(aws ssm get-parameter --with-decryption --name $P/clients/agents-sandbox/issuer-token \
  --query Parameter.Value --output text)
C=(--cacert platform-ca.crt --resolve "platform.internal:8443:$IP" --resolve "platform.internal:443:$IP")

curl "${C[@]}" -X POST https://platform.internal:8443/v1/keys -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"alias":"run-0042-review-1","model":"review-model"}'
KEY=sk-...   # the "key" from the answer
curl "${C[@]}" https://platform.internal/v1/chat/completions -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"model":"review-model","max_tokens":40,"messages":[{"role":"user","content":"In one short sentence: what is a microVM?"}]}'
curl "${C[@]}" -X DELETE https://platform.internal:8443/v1/keys/run-0042-review-1 -H "Authorization: Bearer $TOKEN"
curl "${C[@]}" https://platform.internal:8443/v1/keys/run-0042-review-1 -H "Authorization: Bearer $TOKEN"
```

![The key test through the platform's gateway](images/part-6-04-key-test.jpg)

In this run: Haiku answered (200); the same key on `summary-model` was refused (403); after the delete, the key was refused at once (401). The issuer reported the spend of that one request: **$0.0000222**.

*The CA is read with `--output json`: the CLI's text output of this multi-line value gave an empty file on the host.*

### The same checks from the terminal

```bash
aws ssm get-parameter --region eu-west-1 --name /llm-platform/ready --query Parameter.Value --output text
aws ssm get-parameters-by-path --region eu-west-1 --path /llm-platform --recursive --query 'Parameters[].Name'
aws ssm start-session --region eu-west-1 --target "$(terraform output -raw instance_id)"
```

## Cost and cleanup

The platform host (`t3.large`) costs about $0.09 an hour in `eu-west-1`, with its public IPv4 address (used only for outbound traffic) and two small disks. The one test request cost a fraction of a cent. Between labs, stop the instance (about $4 a month for the disks), or destroy it:

```bash
cd platform/scripts && ./teardown.sh      # refuses while a client is still in the platform's VPC
cd ../terraform && terraform destroy
```

Then delete the parameters the host wrote under `/llm-platform/` (`ready`, `ca-cert`, the client tokens): Terraform didn't create them.

## What the first AWS run found (2026-12-12)

- **A boot deadlock, fixed in both roots.** User data runs inside `cloud-final.service`, and the bootstrap unit is ordered after it, so `systemctl enable --now` waited forever. User data now enables the unit and starts it with `--no-block`.
- **`cosign` pinned:** v3.1.6, its SHA-256 from the release's checksum file, in `platform/host/versions.lock`.
- **`bedrock-preflight.sh`** added; it picks the inference profile that matches the Region (`eu.` in `eu-west-1`).
- **The EU inference profile** works with the platform's role as written: the policy reads the Regions behind the profile.

## Tests that need no AWS account

```bash
python3 -m unittest discover -s sandbox/lambda/ingress/tests -v   # the webhook Lambda, with fakes (seconds)
tests/floci/run.sh                                                # everything below (about 15 minutes)
```

`tests/floci/run.sh` starts its own containers (`p6-floci`, `p6-ollama`, `p6-postgres`, `p6-litellm`; ports on `127.0.0.1` only) and works in a fresh copy of this folder:

| Part | What it proves |
|---|---|
| Both roots on Floci | `validate`, `apply` of the platform, then of the sandbox through the platform's contract; a second plan shows no real change (`drift_check.py` lists the known Floci differences); five wrong inputs stop at plan time; the bundles don't change when only file times or modes do; `destroy` in order, and the teardown check refuses while the sandbox exists |
| The webhook | `webhook_test.py` sends signed deliveries to the deployed Function URL: a bad signature, ping, a new pull request, a redelivery (same run), a new commit (new run), another repository, a closed pull request; and reads the ledger back |
| Secrets | `bootstrap-secrets.sh` stores two canary values; they appear in no state, plan, archive, user data or log |
| LiteLLM | The platform's config and pinned image, with Bedrock's address pointed at Floci, whose Bedrock runtime is a proxy to Ollama: `litellm_test.py` makes 15-minute keys as the issuer will, gets real answers, and checks the model allowlist, the blocked routes, expiry, delete, budget, spend at Haiku 5.5's price, and that no prompt or plain key is stored |
| No AWS | Fake credentials, no AWS config file, every endpoint on `127.0.0.1`, and a final count of every host Terraform sent a request to |

What Floci answers differently from AWS (so these aren't tested here): `cpu_options.nested_virtualization` and an SSM document's format aren't returned, a same-account security group reference comes back as `<account>/sg-…`, and the instance types and Bedrock profiles are Floci's own (the test uses `t3.medium`, `m5.large` and a Bedrock profile Floci knows).

---

[⬅ Part 5](../part-5-parallel-microvms/README.md) · Part 7: the agents in microVMs (coming next)
