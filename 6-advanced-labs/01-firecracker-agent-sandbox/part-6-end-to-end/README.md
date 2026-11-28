# Agents Sandbox, Part 6: end to end (work in progress)

[⬅ Part 5](../part-5-parallel-microvms/README.md)

Part 6 starts from the full solution in Terraform. It's built in two roots:

| Folder | What it creates |
|---|---|
| [`platform/`](platform/) | One EC2 host with LiteLLM (models through Bedrock) and the chat rooms (Synapse). Other labs can use it too: clients read its details from Parameter Store, never from its Terraform state. |
| [`sandbox/`](sandbox/) | The Firecracker host, the webhook Lambda, the run ledger (DynamoDB), the artifacts bucket and two SSM documents. A client of the platform. |

Apply `platform/terraform` first, then `sandbox/terraform`; destroy in the opposite order (`platform/scripts/teardown.sh` refuses while a client is still in the platform's VPC).

**Status (2026-11-28):** the Terraform of both roots and the webhook Lambda are written and tested on [Floci](../../../floci/README.md), the AWS emulator, with no AWS account. The host software (the platform's stack, the supervisor, the guests, the agents) comes next; until then both hosts stop after their first checks and never report ready.

## Tests that need no AWS account

```bash
python3 -m unittest discover -s sandbox/lambda/ingress/tests -v   # the webhook Lambda, with fakes
```

`tests/floci/` holds the provider overrides that point both roots at Floci (`http://127.0.0.1:4566`) and `webhook_test.py`, which sends signed deliveries to the deployed Function URL and reads the ledger back.
