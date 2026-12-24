"""sandboxctl rerun <run id> <ssm command id>: a new run, with a new id, for the commit of an earlier run.

The SSM command id is the request's key, so sending the same command twice makes one run."""
import json
import os
import sys
import time

import boto3

CONFIG = json.load(open("/etc/sandbox/config.json"))
CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
ddb = boto3.client("dynamodb", region_name=CONFIG["region"])
old_id, command = sys.argv[1], sys.argv[2]
old = ddb.get_item(TableName=CONFIG["table"], Key={"pk": {"S": f"RUN#{old_id}"}, "sk": {"S": "META"}})["Item"]
t = time.time()
n = (int(t * 1000) << 80) | int.from_bytes(os.urandom(10), "big")
new_id = "".join(CROCKFORD[(n >> (5 * i)) & 31] for i in range(25, -1, -1))
stamp = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(t)) + f".{int(t * 1000) % 1000:03d}Z"
run = {k: old[k] for k in ("repo", "pr", "base_sha", "head_sha")}
try:
    ddb.transact_write_items(TransactItems=[
        {"Put": {"TableName": CONFIG["table"], "ConditionExpression": "attribute_not_exists(pk)",
                 "Item": {"pk": {"S": f"DELIVERY#rerun-{command}"}, "sk": {"S": "META"}, "run_id": {"S": new_id},
                          "received_at": {"S": stamp}, "expires_at": {"N": str(int(t) + 30 * 86400)}}}},
        {"Put": {"TableName": CONFIG["table"], "ConditionExpression": "attribute_not_exists(pk)",
                 "Item": {"pk": {"S": f"RUN#{new_id}"}, "sk": {"S": "META"}, "kind": {"S": "run"}, "run_id": {"S": new_id},
                          "state": {"S": "ACCEPTED"}, "active_state": {"S": "ACCEPTED"}, "attempt": {"N": "0"},
                          "lease_epoch": {"N": "0"}, "created_at": {"S": stamp}, "updated_at": {"S": stamp},
                          "trigger": {"S": f"rerun:{old_id}"}, "expires_at": {"N": str(int(t) + 90 * 86400)}, **run}}},
        {"Update": {"TableName": CONFIG["table"], "Key": {"pk": {"S": f"SHA#{run['repo']['S']}#{run['head_sha']['S']}"}, "sk": {"S": "META"}},
                    "UpdateExpression": "ADD runs :one SET latest_run = :r, updated_at = :t",
                    "ExpressionAttributeValues": {":one": {"N": "1"}, ":r": {"S": new_id}, ":t": {"S": stamp}}}},
    ])
except ddb.exceptions.TransactionCanceledException:
    print("this rerun request was already recorded")
    sys.exit(0)
open(f"/run/sandbox/wake/{new_id}", "w").close()
print(f"rerun of {old_id}: new run {new_id}")
