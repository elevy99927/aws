"""The webhook path on Floci: signed GitHub-style deliveries to the real Function URL, then the ledger items read
back with the AWS CLI. Standard library only. run.sh calls it with Floci's environment already set.
  python3 webhook_test.py <function url> <webhook secret file> <ledger table> <allowed repo>
"""
import hashlib
import hmac
import json
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

URL, SECRET_FILE, TABLE, REPO = sys.argv[1:5]
SECRET = open(SECRET_FILE, "rb").read().strip()
BASE, HEAD = "1" * 40, "2" * 40
results = []


def post(body, kind="pull_request", delivery=None, secret=SECRET):
    raw = json.dumps(body).encode()
    req = urllib.request.Request(URL, data=raw, method="POST", headers={
        "content-type": "application/json",
        "x-github-event": kind,
        "x-github-delivery": delivery or str(uuid.uuid4()),
        "x-hub-signature-256": "sha256=" + hmac.new(secret, raw, hashlib.sha256).hexdigest(),
    })
    try:
        with urllib.request.urlopen(req, timeout=120) as r:  # the first call starts the function's container
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")


def pr(action="opened", repo=REPO, head=HEAD):
    return {"action": action, "number": 42, "repository": {"full_name": repo, "private": False},
            "pull_request": {"base": {"sha": BASE}, "head": {"sha": head}}}


def get(pk):
    out = subprocess.run(["aws", "dynamodb", "get-item", "--table-name", TABLE, "--consistent-read", "--output", "json",
                          "--key", json.dumps({"pk": {"S": pk}, "sk": {"S": "META"}})],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out or "{}").get("Item")


def check(name, ok, detail=""):
    results.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"   ({detail})" if detail else ""))


code, _ = post(pr(), secret=b"not-the-secret")
check("a bad signature is refused", code == 401, code)

code, body = post({"zen": "hi"}, kind="ping")
check("ping answers pong", (code, body) == (200, "pong"), (code, body))

delivery = str(uuid.uuid4())
code, first = post(pr(), delivery=delivery)
check("opened: 202 and a run id", code == 202 and len((first or {}).get("run_id", "")) == 26, (code, first))
run_id = (first or {}).get("run_id", "-")

run = get(f"RUN#{run_id}") or {}
check("the run is in the ledger, ACCEPTED, with both SHAs",
      run.get("state", {}).get("S") == "ACCEPTED" and run.get("base_sha", {}).get("S") == BASE
      and run.get("head_sha", {}).get("S") == HEAD and "clone_url" not in run, sorted(run))
check("the delivery points at the run", (get(f"DELIVERY#{delivery}") or {}).get("run_id", {}).get("S") == run_id)
sha = get(f"SHA#{REPO}#{HEAD}") or {}
check("the commit pointer counts one run", sha.get("runs", {}).get("N") == "1", sha.get("runs"))

code, again = post(pr(), delivery=delivery)
check("a redelivery reuses the run", code == 200 and again == {"run_id": run_id, "duplicate": True}, (code, again))

code, second = post(pr(action="synchronize"))
sha = get(f"SHA#{REPO}#{HEAD}") or {}
check("a new delivery for the same commit is a new run",
      code == 202 and second.get("run_id") != run_id and sha.get("runs", {}).get("N") == "2", (code, sha.get("runs")))

code, _ = post(pr(repo="someone/else"))
check("another repository is rejected", code == 400, code)

code, _ = post(pr(action="closed"))
check("a closed pull request is ignored", code == 200, code)

print(f"wake command ids: {first.get('command_id') if first else None}, {second.get('command_id') if second else None}"
      " (null means SendCommand failed; the run is still in the ledger)")
print(f"webhook_test.py: {sum(results)} passed, {len(results) - sum(results)} failed")
time.sleep(0)
sys.exit(0 if all(results) else 1)
