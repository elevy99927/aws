"""sandboxctl status: the newest runs in the ledger, one line each (for a person at the host's shell)."""
import json

import boto3

CONFIG = json.load(open("/etc/sandbox/config.json"))
ddb = boto3.client("dynamodb", region_name=CONFIG["region"])

items, kw = [], {}
while True:
    r = ddb.scan(TableName=CONFIG["table"], FilterExpression="sk = :m AND kind = :r",
                 ExpressionAttributeValues={":m": {"S": "META"}, ":r": {"S": "run"}}, **kw)
    items += r["Items"]
    if "LastEvaluatedKey" not in r:
        break
    kw["ExclusiveStartKey"] = r["LastEvaluatedKey"]
items.sort(key=lambda i: i["created_at"]["S"], reverse=True)
print(f"{'RUN':26}  {'PR':>4}  {'COMMIT':7}  {'STATE':11}  {'SLOT':>4}  {'SECONDS':>7}  TOOLS / REASON")
for i in items[:15]:
    g = lambda k, d="": next(iter(i[k].values())) if k in i else d
    tools = {k: v["M"]["status"]["S"] for k, v in i.get("tools", {}).get("M", {}).items()}
    secs = i.get("numbers", {}).get("M", {}).get("run_seconds", {}).get("N", "")
    extra = " ".join(f"{k}={v}" for k, v in tools.items()) or g("failure_reason")
    print(f"{g('run_id'):26}  {g('pr'):>4}  {g('head_sha')[:7]:7}  {g('state'):11}  {g('slot'):>4}  {secs:>7}  {extra}")
