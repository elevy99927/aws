"""The body of LiteLLM's POST /key/generate for one 15-minute key. The issuer (milestone 2) sends it; the Floci test
sends the same body, so what's tested is what the platform will issue.

The lifetime, routes, limits and budget come from the client's entry in the platform's clients input, never from
the caller. No key_type: "llm_api" would replace the route list below with a wider one that includes LiteLLM's
pass-through routes (/bedrock/* and others).
"""
import re

NAME = re.compile(r"^[a-z][a-z0-9_-]{1,30}$")
ALIAS = re.compile(r"^[A-Za-z0-9_-]{1,80}$")
LIFETIME = re.compile(r"^([1-9][0-9]{0,2})([sm])$")  # LiteLLM's duration format; at most 999 minutes
ROUTES = ["/v1/chat/completions", "/chat/completions"]  # the inference route, with and without /v1


def lifetime(policy):
    """The client's key lifetime: "15m" unless its entry says otherwise (tests use "20s")."""
    value = policy.get("key_lifetime", "15m")
    if not LIFETIME.match(value):
        raise ValueError(f"bad key_lifetime {value!r}")
    return value


def key_request(client, alias, model, policy, record_id=None):
    """client: the client's name; alias: the caller's name for the key (e.g. <run_id>-review-1);
    model: one model alias; policy: the client's entry (models, key_budget_usd, key_lifetime, team_id, ...);
    record_id: the issuer's record. LiteLLM refuses a key alias that another existing key has (expired keys stay in
    its table until deleted), so the record id keeps it unique."""
    if not NAME.match(client) or not ALIAS.match(alias):
        raise ValueError("bad client or alias")
    if model not in policy["models"]:
        raise PermissionError(f"client {client} may not use {model}")
    body = {
        "duration": lifetime(policy),
        # "." can't appear in any part, so the split is unambiguous
        "key_alias": f"{client}.{alias}" + (f".{record_id}" if record_id else ""),
        "models": [model],
        "max_budget": float(policy["key_budget_usd"]),
        "rpm_limit": 60,
        "tpm_limit": 200_000,
        "max_parallel_requests": 4,
        "allowed_routes": ROUTES,
        "metadata": {"client": client, "alias": alias},
    }
    if policy.get("team_id"):
        body["team_id"] = policy["team_id"]  # the client's daily budget, enforced by LiteLLM (reconcile makes it)
    return body
