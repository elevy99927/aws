"""The GitHub webhook (Part 6). Verify the signature, keep pull_request opened and synchronize (and ping), record the
run in the ledger with one transaction, wake the host, answer 202.

A redelivery of the same delivery id reuses its run: it never makes a second one. If waking the host fails, the
run stays in the ledger and the host's own loop finds it, so the answer is still 202. No clone URL is read from
the payload: the host fetches github.com/<allowlisted owner/repo> and the two SHAs.

Environment: TABLE, INSTANCE_ID, WAKE_DOCUMENT, REPOS (comma-separated owner/name), SECRET_PARAM.
"""
import base64
import hashlib
import hmac
import json
import os
import re
import time

SHA = re.compile(r"[0-9a-f]{40}")
REPO = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")
DELIVERY = re.compile(r"[0-9a-fA-F-]{36}")
ACTIONS = {"opened", "synchronize"}
CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
DAY = 86400
DELIVERY_TTL_DAYS = 30
RUN_TTL_DAYS = 90
TRIES = 3

_clients = {}
_secret = None  # read once per cold start


def client(name):
    """boto3 clients, made on first use (the unit tests put fakes here instead)."""
    if name not in _clients:
        import boto3  # in the Lambda runtime; not needed by the tests

        _clients[name] = boto3.client(name)
    return _clients[name]


def reply(code, result, **log):
    print(json.dumps({"status": code, "result": result, **log}))  # one line per delivery, nothing from the body
    return {"statusCode": code, "headers": {"content-type": "application/json"}, "body": json.dumps(result)}


def new_run_id(now_ms=None):
    """A ULID: 48 bits of milliseconds, then 80 random bits, in Crockford base32. Sorts by time."""
    ms = int(time.time() * 1000) if now_ms is None else now_ms
    n = (ms << 80) | int.from_bytes(os.urandom(10), "big")
    return "".join(CROCKFORD[(n >> (5 * i)) & 31] for i in range(25, -1, -1))


def av(value):
    """A Python value as a DynamoDB attribute value (only the types the ledger items use)."""
    if isinstance(value, bool):
        return {"BOOL": value}
    if isinstance(value, int):
        return {"N": str(value)}
    if isinstance(value, str):
        return {"S": value}
    raise TypeError(type(value))


def item(**fields):
    return {k: av(v) for k, v in fields.items()}


def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(t)) + f".{int(t * 1000) % 1000:03d}Z"


def record_run(table, delivery, run):
    """One transaction: the delivery (only if new), the run, and the per-commit pointer. Returns (run_id, is_new)."""
    ddb = client("dynamodb")
    for attempt in range(1, TRIES + 1):
        now = time.time()
        run_id = new_run_id(int(now * 1000))
        sha_key = f"SHA#{run['repo']}#{run['head_sha']}"
        try:
            ddb.transact_write_items(
                TransactItems=[
                    {
                        "Put": {
                            "TableName": table,
                            "Item": item(pk=f"DELIVERY#{delivery}", sk="META", run_id=run_id, received_at=iso(now),
                                         expires_at=int(now) + DELIVERY_TTL_DAYS * DAY),
                            "ConditionExpression": "attribute_not_exists(pk)",
                        }
                    },
                    {
                        "Put": {
                            "TableName": table,
                            "Item": item(pk=f"RUN#{run_id}", sk="META", kind="run", run_id=run_id, delivery=delivery,
                                         state="ACCEPTED", active_state="ACCEPTED", attempt=0, lease_epoch=0,
                                         created_at=iso(now), updated_at=iso(now),
                                         expires_at=int(now) + RUN_TTL_DAYS * DAY, **run),
                            "ConditionExpression": "attribute_not_exists(pk)",
                        }
                    },
                    {
                        "Update": {
                            "TableName": table,
                            "Key": item(pk=sha_key, sk="META"),
                            "UpdateExpression": "ADD runs :one SET latest_run = :run, updated_at = :now, expires_at = :exp",
                            "ExpressionAttributeValues": {":one": av(1), ":run": av(run_id), ":now": av(iso(now)),
                                                          ":exp": av(int(now) + RUN_TTL_DAYS * DAY)},
                        }
                    },
                ]
            )
            return run_id, True
        except Exception as e:  # botocore's ClientError; matched by code so the tests need no botocore
            if getattr(e, "response", {}).get("Error", {}).get("Code") != "TransactionCanceledException":
                raise
            # Cancelled: either this delivery is already recorded (a redelivery), or another write got in the way.
            seen = ddb.get_item(TableName=table, Key=item(pk=f"DELIVERY#{delivery}", sk="META"), ConsistentRead=True)
            if "Item" in seen:
                return seen["Item"]["run_id"]["S"], False
            time.sleep(0.05 * attempt)
    raise RuntimeError("ledger busy")


def handler(event, context):
    global _secret
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    body = event.get("body") or ""
    raw = base64.b64decode(body) if event.get("isBase64Encoded") else body.encode()
    delivery = headers.get("x-github-delivery", "")
    log_delivery = delivery if DELIVERY.fullmatch(delivery) else "-"

    # 1. The signature, over the exact bytes received, before anything is parsed.
    signature = headers.get("x-hub-signature-256")
    if not signature:
        return reply(401, "missing signature", delivery=log_delivery)
    if _secret is None:
        param = client("ssm").get_parameter(Name=os.environ["SECRET_PARAM"], WithDecryption=True)
        _secret = param["Parameter"]["Value"].encode()
    expected = "sha256=" + hmac.new(_secret, raw, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(expected, signature):
        return reply(401, "bad signature", delivery=log_delivery)

    # 2. Which events, which fields.
    kind = headers.get("x-github-event")
    if kind == "ping":
        return reply(200, "pong", delivery=log_delivery)
    if not DELIVERY.fullmatch(delivery):
        return reply(400, "missing delivery id", delivery=log_delivery)
    try:
        payload = json.loads(raw)
    except ValueError:
        return reply(400, "not JSON", delivery=log_delivery)
    action = payload.get("action")
    if kind != "pull_request" or action not in ACTIONS:
        return reply(200, "ignored", delivery=delivery, event=kind, action=action)

    try:
        pr = payload["pull_request"]
        repository = payload["repository"]
        run = {
            "repo": repository["full_name"],
            "pr": payload["number"],
            "base_sha": pr["base"]["sha"],
            "head_sha": pr["head"]["sha"],
            "trigger": f"webhook:{action}",
        }
        private = repository.get("private")
    except (KeyError, TypeError):
        return reply(400, "rejected", delivery=delivery, reason="missing fields")
    allowed = set(filter(None, os.environ.get("REPOS", "").split(",")))
    if (
        not isinstance(run["repo"], str) or not REPO.fullmatch(run["repo"]) or run["repo"] not in allowed
        or not isinstance(run["pr"], int) or isinstance(run["pr"], bool) or not 0 < run["pr"] < 10_000_000
        or not isinstance(run["base_sha"], str) or not SHA.fullmatch(run["base_sha"])
        or not isinstance(run["head_sha"], str) or not SHA.fullmatch(run["head_sha"])
    ):
        return reply(400, "rejected", delivery=delivery, repo=str(run["repo"])[:100])
    if private is not False:
        return reply(422, "private repositories are not supported", delivery=delivery, repo=run["repo"])

    # 3. Record the run, then wake the host. A redelivery gets the run it already has.
    run_id, is_new = record_run(os.environ["TABLE"], delivery, run)
    log = dict(delivery=delivery, run_id=run_id, action=action, pr=run["pr"], sha=run["head_sha"][:7])
    if not is_new:
        return reply(200, {"run_id": run_id, "duplicate": True}, **log)
    command_id = None
    try:
        command_id = client("ssm").send_command(
            InstanceIds=[os.environ["INSTANCE_ID"]],
            DocumentName=os.environ["WAKE_DOCUMENT"],
            Comment=f"{run['repo']} pr-{run['pr']} {run['head_sha'][:7]}"[:100],
            Parameters={"runId": [run_id]},
        )["Command"]["CommandId"]
    except Exception as e:  # the host's loop finds the run in the ledger anyway
        log["wake_error"] = type(e).__name__
    return reply(202, {"run_id": run_id, "command_id": command_id}, **log)
