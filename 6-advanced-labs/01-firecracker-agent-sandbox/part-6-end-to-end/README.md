# Agents Sandbox, Part 6: end to end (work in progress)

[⬅ Part 5](../part-5-parallel-microvms/README.md)

Part 6 starts from the full solution in Terraform. It's built in two roots:

| Folder | What it creates |
|---|---|
| [`platform/`](platform/) | One EC2 host with LiteLLM (models through Bedrock) and the chat rooms (Synapse). Other labs can use it too: clients read its details from Parameter Store, never from its Terraform state. |
| [`sandbox/`](sandbox/) | The Firecracker host, the webhook Lambda, the run ledger (DynamoDB), the artifacts bucket and two SSM documents. A client of the platform. |

Apply `platform/terraform` first, then `sandbox/terraform`; destroy in the opposite order (`platform/scripts/teardown.sh` refuses while a client is still in the platform's VPC).

**Status (2026-11-28):** the Terraform of both roots and the webhook Lambda are written and tested with no AWS account, on [Floci](../../../floci/README.md), the AWS emulator. The platform's LiteLLM is tested with a small Qwen model standing in for Claude. The host software (the platform's stack, the supervisor, the guests, the agents) comes next; until then both hosts stop after their first checks and never report ready.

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
