"""Write LiteLLM's config file from the platform's model aliases. Bootstrap calls it on the host; the Floci test
calls it with --bedrock-endpoint, so the test runs the same config with only Bedrock's address changed.

  python3 render_config.py --models '{"review-model": "us.anthropic.claude-haiku-5-5"}' --region us-east-1 \
      [--bedrock-endpoint http://p6-floci:4566] > config.yaml

The output is JSON, which LiteLLM reads as YAML. The master key and the database address come from the
environment (os.environ/...), never from this file.
"""
import argparse
import json
import re
import sys

# Anthropic's list price for Claude Haiku 5.5, per token (USD 0.10 and 0.50 per million). Bedrock's own price
# list is checked in milestone 1; LiteLLM uses these numbers for each key's spend and budget.
PRICES = {
    "anthropic.claude-haiku-5-5": (0.10e-6, 0.50e-6),
    "anthropic.claude-sonnet-5-5": (2.00e-6, 10.00e-6),
}
ALIAS = re.compile(r"^[a-z][a-z0-9-]{1,40}$")
PROFILE = re.compile(r"^(us|eu|apac|global)\.[a-z0-9.-]+(:[0-9]+)?$")


def model_entry(alias, profile, region, endpoint):
    base = profile.split(".", 1)[1]  # us.anthropic.claude-haiku-5-5 -> anthropic.claude-haiku-5-5
    params = {
        "model": f"bedrock/converse/{profile}",
        "aws_region_name": region,
        # Haiku 5.5 refuses a non-default temperature or top_p; some tools always send one.
        "additional_drop_params": ["temperature", "top_p"],
    }
    if endpoint:
        params["aws_bedrock_runtime_endpoint"] = endpoint
    entry = {"model_name": alias, "litellm_params": params}
    if base in PRICES:
        entry["model_info"] = {"input_cost_per_token": PRICES[base][0], "output_cost_per_token": PRICES[base][1]}
    return entry


def render(models, region, endpoint=None):
    for alias, profile in models.items():
        if not ALIAS.match(alias) or not PROFILE.match(profile):
            raise ValueError(f"bad model entry: {alias} = {profile}")
    return {
        "model_list": [model_entry(a, p, region, endpoint) for a, p in sorted(models.items())],
        "litellm_settings": {
            "drop_params": True,
            "request_timeout": 300,
            "num_retries": 1,
        },
        "general_settings": {
            "master_key": "os.environ/LITELLM_MASTER_KEY",
            "database_url": "os.environ/DATABASE_URL",
            "store_prompts_in_spend_logs": False,  # no prompt or response is kept
            "allow_client_side_credentials": False,  # a caller can't bring its own keys or api_base
        },
    }


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", required=True, help="JSON: alias -> Bedrock inference profile id")
    ap.add_argument("--region", required=True)
    ap.add_argument("--bedrock-endpoint", default=None, help="tests only: Bedrock runtime's address")
    a = ap.parse_args(argv)
    json.dump(render(json.loads(a.models), a.region, a.bedrock_endpoint), sys.stdout, indent=2)
    print()


if __name__ == "__main__":
    main()
